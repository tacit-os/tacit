package backend

import (
	"context"
	"crypto/rand"
	"database/sql"
	"encoding/hex"
	"encoding/json"
	"errors"
	_ "modernc.org/sqlite"
	"net/http"
	"net/mail"
	"net/url"
	"os"
	"path/filepath"
	"strings"
	"sync"
	"time"
)

type Store struct {
	attachmentSearchCancel context.CancelFunc
	attachmentSearchDone   chan struct{}
	remoteImagesHTTP       *http.Client
	remoteImagesStop       chan struct{}
	remoteImagesDone       chan struct{}
	remoteImagesClose      sync.Once
	removals               chan struct{}
	removalsCancel         context.CancelFunc
	removalsDone           chan struct{}
	jmapSyncMu             sync.Mutex
	db                     *sql.DB
	searchDB               *sql.DB
	path                   string
	remoteTransports       AccountProviders
}

func id() string {
	var b [16]byte
	if _, e := rand.Read(b[:]); e != nil {
		panic(e)
	}
	return hex.EncodeToString(b[:])
}
func Open(path string) (*Store, error) {
	return OpenWithPDFWorker(path, "")
}

// OpenWithPDFWorker enables PDF indexing through the daemon executable.
func OpenWithPDFWorker(path, worker string) (*Store, error) {
	if e := os.MkdirAll(filepath.Dir(path), 0700); e != nil {
		return nil, e
	}
	f, e := os.OpenFile(path, os.O_CREATE|os.O_RDWR, 0600)
	if e != nil {
		return nil, e
	}
	f.Close()
	if e = os.Chmod(path, 0600); e != nil {
		return nil, e
	}
	db, e := sql.Open("sqlite", path)
	if e != nil {
		return nil, e
	}
	db.SetMaxOpenConns(1)
	s := &Store{db: db, path: path}
	if e = s.init(); e != nil {
		db.Close()
		return nil, e
	}
	if err := s.upgradeBodyParts(); err != nil {
		db.Close()
		return nil, err
	}
	// A search can read the last committed WAL snapshot during a sync batch.
	absolute, err := filepath.Abs(path)
	if err != nil {
		db.Close()
		return nil, err
	}
	uri := url.URL{Scheme: "file", Path: absolute, RawQuery: "mode=ro&_pragma=busy_timeout(5000)"}
	s.searchDB, err = sql.Open("sqlite", uri.String())
	if err != nil {
		db.Close()
		return nil, err
	}
	s.searchDB.SetMaxOpenConns(1)
	if err := s.searchDB.Ping(); err != nil {
		s.searchDB.Close()
		db.Close()
		return nil, err
	}
	searchContext, cancelSearch := context.WithCancel(context.Background())
	s.attachmentSearchCancel = cancelSearch
	s.attachmentSearchDone = make(chan struct{})
	go s.runAttachmentSearch(searchContext, worker)
	s.remoteImagesHTTP = remoteImageHTTPClient()
	s.remoteImagesStop = make(chan struct{})
	s.remoteImagesDone = make(chan struct{})
	go s.runRemoteImageCleanup()
	removalContext, cancelRemovals := context.WithCancel(context.Background())
	s.removals = make(chan struct{}, 1)
	s.removalsCancel = cancelRemovals
	s.removalsDone = make(chan struct{})
	go s.runAccountRemovals(removalContext)
	return s, nil
}
func (s *Store) Close() error {
	s.remoteImagesClose.Do(func() {
		s.attachmentSearchCancel()
		<-s.attachmentSearchDone
		s.removalsCancel()
		<-s.removalsDone
		close(s.remoteImagesStop)
		<-s.remoteImagesDone
		s.remoteImagesHTTP.CloseIdleConnections()
	})
	return errors.Join(s.searchDB.Close(), s.db.Close())
}
func mapped(e error) error {
	if errors.Is(e, sql.ErrNoRows) {
		return ErrNotFound
	}
	return e
}

// Load one year before opening the mailbox. In Elsweiler et al. (SIGIR 2011),
// about 7% of reopened messages were older than a year. Older mail follows in
// the background. https://doi.org/10.1145/2009916.2009925
const initialImportYears = 1

const recentImportKey = "recent-import-ready:"

const pendingImportKey = "initial-import:"

const selectAccounts = `SELECT id,name,email,provider,
    EXISTS(SELECT 1 FROM metadata WHERE key='initial-import:' || accounts.id),
    EXISTS(SELECT 1 FROM metadata WHERE key='recent-import-ready:' || accounts.id) FROM accounts`

func (s *Store) Account(ctx context.Context, id string) (Account, error) {
	var a Account
	e := s.db.QueryRowContext(ctx, selectAccounts+" WHERE id=?", id).Scan(&a.ID, &a.Name, &a.Email, &a.Provider, &a.ImportPending, &a.RecentImportReady)
	return a, mapped(e)
}
func (s *Store) Accounts(ctx context.Context) ([]Account, error) {
	rows, e := s.db.QueryContext(ctx, `SELECT id,name,email,provider,
		EXISTS(SELECT 1 FROM metadata WHERE key='initial-import:' || accounts.id),
		EXISTS(SELECT 1 FROM metadata WHERE key='recent-import-ready:' || accounts.id),
		COALESCE((SELECT value FROM metadata WHERE key='imap-sync-snapshot:' || accounts.id),''),
        CASE WHEN EXISTS(SELECT 1 FROM metadata WHERE key IN ('gmail-history:'||accounts.id,'gmail-import:'||accounts.id))
            OR EXISTS(SELECT 1 FROM messages WHERE account_id=accounts.id AND remote_id LIKE 'gmail:%') THEN 'gmail' ELSE '' END,
		(SELECT count(*) FROM messages WHERE account_id=accounts.id AND mailbox NOT IN ('Drafts','Outbox'))
		FROM accounts ORDER BY id`)
	if e != nil {
		return nil, e
	}
	defer rows.Close()
	a := []Account{}
	for rows.Next() {
		var x Account
		var snapshot string
		if e = rows.Scan(&x.ID, &x.Name, &x.Email, &x.Provider, &x.ImportPending, &x.RecentImportReady, &snapshot, &x.CategoryProvider, &x.MessageCount); e != nil {
			return nil, e
		}
		if snapshot != "" {
			if e := json.Unmarshal([]byte(snapshot), &x.SyncSnapshot); e != nil {
				return nil, e
			}
		}
		describe(&x)
		a = append(a, x)
	}
	return a, rows.Err()
}
func validAddress(a Address) bool {
	if strings.ContainsAny(a.Name+a.Email, "\r\n") {
		return false
	}
	parsed, e := mail.ParseAddress(a.Email)
	return e == nil && parsed.Address == a.Email
}
func validate(m Message) error {
	if !validAddress(m.From) || strings.ContainsAny(m.Subject, "\r\n") {
		return ErrInvalid
	}
	for _, list := range [][]Address{m.To, m.Cc, m.Bcc} {
		for _, a := range list {
			if !validAddress(a) {
				return ErrInvalid
			}
		}
	}
	for _, a := range m.Attachments {
		if a.ID == "" && !validAttachment(a.Filename, defaultMediaType(a.MediaType)) {
			return ErrInvalid
		}
	}
	return nil
}
func normalise(m Message) Message {
	if m.ID == "" {
		m.ID = id()
	}
	if m.ConversationID == "" {
		m.ConversationID = m.ID
	}
	if m.Date.IsZero() {
		m.Date = time.Now().UTC()
	}
	if m.Attachments == nil {
		m.Attachments = []Attachment{}
	}
	for i := range m.Attachments {
		a := &m.Attachments[i]
		if a.ID == "" {
			a.ID = id()
		}
		if a.Data != nil {
			a.Size = len(a.Data)
		}
		if a.MediaType == "" {
			a.MediaType = "application/octet-stream"
		}
	}
	return m
}
func (s *Store) write(ctx context.Context, tx *sql.Tx, m Message) error {
	var e error
	m, e = s.prepareAttachments(ctx, tx, m)
	if e != nil {
		return e
	}
	m.BodyParts, e = s.prepareBodyParts(ctx, tx, m)
	if e != nil {
		return e
	}
	b, e := json.Marshal(m)
	if e != nil {
		return e
	}
	search := m.Subject + " " + m.BodyText + " " + m.From.Name + " " + m.From.Email
	for _, a := range append(append(append([]Address{}, m.To...), m.Cc...), m.Bcc...) {
		search += " " + a.Name + " " + a.Email
	}
	for _, a := range m.Attachments {
		search += " " + a.Filename
	}
	_, e = tx.ExecContext(ctx, `INSERT INTO messages(id,account_id,remote_id,conversation_id,mailbox,date,payload,search_text) VALUES(?,?,NULLIF(?,''),?,?,?,?,?) ON CONFLICT(id) DO UPDATE SET remote_id=excluded.remote_id,conversation_id=excluded.conversation_id,mailbox=excluded.mailbox,date=excluded.date,payload=excluded.payload,search_text=excluded.search_text`, m.ID, m.AccountID, m.RemoteID, m.ConversationID, m.Mailbox, m.Date.UTC().Format(time.RFC3339Nano), b, search)
	if e != nil {
		return e
	}
	if len(m.Headers) > 0 {
		fields, e := json.Marshal(m.Headers)
		if e != nil {
			return e
		}
		if _, e = tx.ExecContext(ctx, `INSERT INTO message_headers(id,fields) VALUES(?,?) ON CONFLICT(id) DO UPDATE SET fields=excluded.fields`, m.ID, fields); e != nil {
			return e
		}
	}
	if _, e = tx.ExecContext(ctx, `DELETE FROM search WHERE rowid=(SELECT search_row FROM message_search_rows WHERE message_id=?)`, m.ID); e != nil {
		return e
	}
	indexed, e := tx.ExecContext(ctx, `INSERT INTO search(message_id,content) VALUES(?,?)`, m.ID, search)
	if e != nil {
		return e
	}
	row, e := indexed.LastInsertId()
	if e != nil {
		return e
	}
	_, e = tx.ExecContext(ctx, `INSERT OR REPLACE INTO message_search_rows(message_id,search_row) VALUES(?,?)`, m.ID, row)
	return e
}
func read(ctx context.Context, q interface {
	QueryRowContext(context.Context, string, ...any) *sql.Row
}, id string) (Message, error) {
	var b []byte
	var m Message
	e := q.QueryRowContext(ctx, `SELECT payload FROM messages WHERE id=?`, id).Scan(&b)
	if e != nil {
		return m, mapped(e)
	}
	e = json.Unmarshal(b, &m)
	return m, e
}
func (s *Store) Get(ctx context.Context, id string) (Message, error) { return read(ctx, s.db, id) }

// Headers returns the header fields a mail arrived with. Mail written here (drafts, sent mail) and mail imported
// before headers were kept has no stored header: it gets the main fields rebuilt from the message itself.
func (s *Store) Headers(ctx context.Context, id string) ([]HeaderField, error) {
	m, e := s.Get(ctx, id)
	if e != nil {
		return nil, e
	}
	var b []byte
	e = s.db.QueryRowContext(ctx, `SELECT fields FROM message_headers WHERE id=?`, id).Scan(&b)
	if errors.Is(e, sql.ErrNoRows) {
		return mainHeaderFields(m), nil
	}
	if e != nil {
		return nil, e
	}
	fields := []HeaderField{}
	return fields, json.Unmarshal(b, &fields)
}

func mainHeaderFields(m Message) []HeaderField {
	address := func(a Address) string {
		if a.Name == "" {
			return a.Email
		}
		return a.Name + " <" + a.Email + ">"
	}
	list := func(addresses []Address) string {
		var parts []string
		for _, a := range addresses {
			parts = append(parts, address(a))
		}
		return strings.Join(parts, ", ")
	}
	fields := []HeaderField{}
	for _, field := range []HeaderField{
		{"From", address(m.From)}, {"To", list(m.To)}, {"Cc", list(m.Cc)}, {"Bcc", list(m.Bcc)},
		{"Subject", m.Subject}, {"Message-ID", m.MessageID}, {"In-Reply-To", m.InReplyTo},
	} {
		if field.Value != "" {
			fields = append(fields, field)
		}
	}
	if !m.Date.IsZero() {
		fields = append(fields, HeaderField{"Date", m.Date.Format(time.RFC1123Z)})
	}
	return fields
}
func (s *Store) SaveDraft(ctx context.Context, m Message) (Message, error) {
	a, e := s.Account(ctx, m.AccountID)
	if e != nil {
		return m, e
	}
	if m.From.Email == "" {
		m.From = Address{a.Name, a.Email}
	}
	if m.From.Email != a.Email {
		return m, ErrInvalid
	}
	if e = validate(m); e != nil {
		return m, e
	}
	tx, e := s.db.BeginTx(ctx, nil)
	if e != nil {
		return m, e
	}
	defer tx.Rollback()
	var provider string
	if e := tx.QueryRowContext(ctx, "SELECT provider FROM accounts WHERE id=?", m.AccountID).Scan(&provider); e != nil {
		return m, mapped(e)
	}
	if provider == removingIMAP || provider == stoppingIMAP {
		return m, ErrConflict
	}
	if m.ID != "" {
		old, e := read(ctx, tx, m.ID)
		if e != nil {
			return m, e
		}
		if old.Mailbox != "Drafts" || old.AccountID != m.AccountID {
			return m, ErrConflict
		}
	}
	if m.ReplySourceID != "" {
		parent, err := read(ctx, tx, m.ReplySourceID)
		if err != nil {
			return m, err
		}
		if parent.AccountID != m.AccountID {
			return m, ErrInvalid
		}
		m.ConversationID = parent.ConversationID
		m.InReplyTo = parent.MessageID
		m.References = append([]string{}, parent.References...)
		if len(m.References) == 0 && parent.InReplyTo != "" {
			m.References = append(m.References, parent.InReplyTo)
		}
		if parent.MessageID != "" {
			m.References = append(m.References, parent.MessageID)
		}
	}
	m = normalise(m)
	m.Mailbox = "Drafts"
	m.BodyParts = nil
	m.Unread = false
	m, e = s.prepareAttachments(ctx, tx, m)
	if e != nil {
		return m, e
	}
	if e = s.write(ctx, tx, m); e != nil {
		return m, e
	}
	return m, tx.Commit()
}

func (s *Store) Patch(ctx context.Context, id string, p MessagePatch) (Message, error) {
	s.jmapSyncMu.Lock()
	defer s.jmapSyncMu.Unlock()
	tx, e := s.db.BeginTx(ctx, nil)
	if e != nil {
		return Message{}, e
	}
	defer tx.Rollback()
	m, e := read(ctx, tx, id)
	if e != nil {
		return m, e
	}
	if p.Unread != nil {
		m.Unread = *p.Unread
	}
	if p.Flagged != nil {
		m.Flagged = *p.Flagged
	}
	if p.Mailbox != "" {
		switch p.Mailbox {
		case "Inbox", "Archive", "Trash", "Spam", "Sent", "Drafts":
		default:
			return m, ErrInvalid
		}
		if m.Mailbox == "Outbox" || (m.Mailbox == "Drafts" && p.Mailbox != "Trash") || (p.Mailbox == "Drafts" && (m.Mailbox != "Trash" || m.RemoteID != "")) || (p.Mailbox == "Sent" && m.RemoteID == "") {
			return m, ErrConflict
		}
	}
	remotePatch := p
	if remotePatch.Mailbox == m.Mailbox {
		remotePatch.Mailbox = ""
	}
	messages := []Message{m}
	if err := s.mutateRemote(ctx, tx, messages, remotePatch); err != nil {
		return m, err
	}
	m = messages[0]
	if p.Mailbox != "" {
		if p.Mailbox == "Trash" && m.Mailbox != "Trash" {
			m.TrashOrigin = m.Mailbox
		} else if p.Mailbox != "Trash" {
			m.TrashOrigin = ""
		}
		m.Mailbox = p.Mailbox
	}
	if e = s.write(ctx, tx, m); e != nil {
		return m, e
	}
	return m, tx.Commit()
}

type MailboxCount struct {
	AccountID string `json:"account_id"`
	Mailbox   string `json:"mailbox"`
	Unread    int    `json:"unread"`
	Total     int    `json:"total"`
}

func (s *Store) MailboxCounts(ctx context.Context) ([]MailboxCount, error) {
	rows, err := s.db.QueryContext(ctx, `
		-- Read from the list's own copy of each message, which leaves the bodies out: counting the full messages
		-- took most of a minute in a large mailbox, and held up every other request while it ran.
		WITH cached AS MATERIALIZED (
			SELECT account_id, mailbox, unread, json_extract(summary, '$.flagged') AS flagged,
				gmail_sent AS sent_from_inbox, COALESCE(json_extract(summary, '$.to_self'), 0) AS to_self
			FROM message_list WHERE mailbox != 'Drafts' AND mailbox != 'Outbox' AND `+visibleMailAccount+`
		), folders AS (
			SELECT account_id, CASE WHEN sent_from_inbox THEN 'Sent' ELSE mailbox END AS folder, unread FROM cached
			UNION ALL
			-- Mail to oneself is sent and arrives: it counts in both.
			SELECT account_id, 'Inbox', unread FROM cached WHERE sent_from_inbox AND to_self
			UNION ALL
			SELECT account_id, 'Starred', unread FROM cached WHERE flagged AND mailbox != 'Trash' AND mailbox != 'Starred'
		)
		SELECT account_id, folder, sum(unread), count(*) FROM folders GROUP BY account_id, folder`)
	if err != nil {
		return nil, err
	}
	defer rows.Close()

	counts := []MailboxCount{}
	for rows.Next() {
		var count MailboxCount
		if err := rows.Scan(&count.AccountID, &count.Mailbox, &count.Unread, &count.Total); err != nil {
			return nil, err
		}
		counts = append(counts, count)
	}
	return counts, rows.Err()
}

// CategoryCount is how much mail a Gmail inbox category of an account holds, counted as its list shows it.
type CategoryCount struct {
	AccountID string `json:"account_id"`
	Category  string `json:"category"`
	Unread    int    `json:"unread"`
	Total     int    `json:"total"`
}

// CategoryCounts counts the mail in each Gmail inbox category, by the same rules the category's list follows: mail
// Gmail marks as personal, or with no category at all, is personal.
func (s *Store) CategoryCounts(ctx context.Context) ([]CategoryCount, error) {
	has := func(label string) string {
		return `EXISTS(SELECT 1 FROM json_each(summary,'$.gmail_labels') WHERE value='` + label + `')`
	}
	rows, err := s.db.QueryContext(ctx, `
		WITH inbox AS MATERIALIZED (
			SELECT account_id, unread, `+has("CATEGORY_PERSONAL")+` AS personal,
				`+has("CATEGORY_PROMOTIONS")+` AS promotions, `+has("CATEGORY_SOCIAL")+` AS social,
				`+has("CATEGORY_UPDATES")+` AS updates, `+has("CATEGORY_FORUMS")+` AS forums
			FROM message_list WHERE mailbox='Inbox' AND `+visibleMailAccount+`
				AND (NOT gmail_sent OR COALESCE(json_extract(summary,'$.to_self'),0))
				AND (json_extract(summary,'$.remote_id') LIKE 'gmail:%' OR COALESCE(json_array_length(summary,'$.gmail_labels'),0)>0)
		)
		SELECT account_id, 'personal', sum(unread), count(*) FROM inbox
			WHERE personal OR NOT (promotions OR social OR updates OR forums) GROUP BY account_id
		UNION ALL SELECT account_id, 'promotions', sum(unread), count(*) FROM inbox WHERE promotions GROUP BY account_id
		UNION ALL SELECT account_id, 'social', sum(unread), count(*) FROM inbox WHERE social GROUP BY account_id
		UNION ALL SELECT account_id, 'updates', sum(unread), count(*) FROM inbox WHERE updates GROUP BY account_id
		UNION ALL SELECT account_id, 'forums', sum(unread), count(*) FROM inbox WHERE forums GROUP BY account_id`)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	counts := []CategoryCount{}
	for rows.Next() {
		var count CategoryCount
		if err := rows.Scan(&count.AccountID, &count.Category, &count.Unread, &count.Total); err != nil {
			return nil, err
		}
		counts = append(counts, count)
	}
	return counts, rows.Err()
}

func (s *Store) List(ctx context.Context, q Query) (Page, error) {
	p := Page{Messages: []Message{}, Limit: q.Limit, Offset: q.Offset}
	if p.Limit == 0 {
		p.Limit = 50
	}
	if p.Limit < 1 || p.Limit > 100 || p.Offset < 0 {
		return p, ErrInvalid
	}
	where := " WHERE " + visibleMailAccount
	args := []any{}
	if q.AccountID != "" {
		where += " AND account_id=?"
		args = append(args, q.AccountID)
	}
	if q.Mailbox != "" {
		if q.Mailbox == "Sent" {
			where += ` AND (mailbox='Sent' OR (mailbox='Inbox' AND remote_id LIKE 'gmail:%'
				AND EXISTS (SELECT 1 FROM json_each(payload,'$.gmail_labels') WHERE value='SENT')))`
		} else {
			where += " AND mailbox=?"
			args = append(args, q.Mailbox)
		}
	}
	if fields := strings.Fields(q.Search); len(fields) > 0 {
		for i, f := range fields {
			fields[i] = `"` + strings.ReplaceAll(f, `"`, `""`) + `"*`
		}
		where += messageSearchMatch
		term := strings.Join(fields, " AND ")
		args = append(args, term, term)
	}
	if e := s.db.QueryRowContext(ctx, `SELECT count(*) FROM messages`+where, args...).Scan(&p.Total); e != nil {
		return p, e
	}
	args = append(args, p.Limit, p.Offset)
	rows, e := s.db.QueryContext(ctx, `SELECT payload FROM messages`+where+` ORDER BY date DESC,id DESC LIMIT ? OFFSET ?`, args...)
	if e != nil {
		return p, e
	}
	defer rows.Close()
	for rows.Next() {
		var b []byte
		var m Message
		if e = rows.Scan(&b); e != nil {
			return p, e
		}
		if e = json.Unmarshal(b, &m); e != nil {
			return p, e
		}
		p.Messages = append(p.Messages, m)
	}
	return p, rows.Err()
}
func (s *Store) Conversation(ctx context.Context, account, conversation string) ([]Message, error) {
	if account == "" {
		return nil, ErrInvalid
	}
	rows, e := s.db.QueryContext(ctx, `SELECT payload FROM messages WHERE account_id=? AND conversation_id=? AND `+visibleMailAccount+` ORDER BY date,id`, account, conversation)
	if e != nil {
		return nil, e
	}
	defer rows.Close()
	out := []Message{}
	for rows.Next() {
		var b []byte
		var m Message
		if e = rows.Scan(&b); e != nil {
			return nil, e
		}
		if e = json.Unmarshal(b, &m); e != nil {
			return nil, e
		}
		out = append(out, m)
	}
	return out, rows.Err()
}
func (s *Store) Cursor(ctx context.Context, account string) (string, error) {
	var c string
	e := s.db.QueryRowContext(ctx, `SELECT cursor FROM cursors WHERE account_id=?`, account).Scan(&c)
	if errors.Is(e, sql.ErrNoRows) {
		return "0", nil
	}
	return c, e
}
func (s *Store) CacheBatch(ctx context.Context, account string, b Batch) (SyncResult, error) {
	r := SyncResult{Cursor: b.Cursor, HasMore: b.HasMore}
	if _, e := s.Account(ctx, account); e != nil {
		return r, e
	}
	for _, m := range b.Messages {
		if m.RemoteID == "" || validate(m) != nil {
			return r, ErrInvalid
		}
	}
	tx, e := s.db.BeginTx(ctx, nil)
	if e != nil {
		return r, e
	}
	defer tx.Rollback()
	for _, remote := range b.Removed {
		var local string
		err := tx.QueryRowContext(ctx, "SELECT id FROM messages WHERE account_id=? AND remote_id=?", account, remote).Scan(&local)
		if errors.Is(err, sql.ErrNoRows) {
			continue
		}
		if err != nil {
			return r, err
		}
		if err := deleteMessage(ctx, tx, local); err != nil {
			return r, err
		}
		r.Received++
	}
	for _, m := range b.Messages {
		m.AccountID = account
		jmap := strings.HasPrefix(m.RemoteID, jmapRemotePrefix)
		if jmap {
			var ignored bool
			if err := tx.QueryRowContext(ctx, "SELECT EXISTS(SELECT 1 FROM metadata WHERE key=?)",
				ignoredIMAPPrefix+account+":"+m.RemoteID).Scan(&ignored); err != nil {
				return r, err
			}
			if ignored {
				continue
			}
		}
		var existing string
		e = tx.QueryRowContext(ctx, `SELECT id FROM messages WHERE account_id=? AND remote_id=?`, account, m.RemoteID).Scan(&existing)
		if e == nil {
			old, e := read(ctx, tx, existing)
			if e != nil {
				return r, e
			}
			m.ID = old.ID
			if !jmap {
				m.Unread = old.Unread
				m.Flagged = old.Flagged
				m.Mailbox = old.Mailbox
				m.TrashOrigin = old.TrashOrigin
			} else {
				m.ReplySourceID = old.ReplySourceID
				if len(m.Bcc) == 0 {
					m.Bcc = old.Bcc
				}
				if m.Mailbox == "Trash" {
					m.TrashOrigin = old.TrashOrigin
					if old.Mailbox != "Trash" {
						m.TrashOrigin = old.Mailbox
					}
				}
			}
			if m.ConversationID == "" {
				m.ConversationID = old.ConversationID
			}
		} else if !errors.Is(e, sql.ErrNoRows) {
			return r, e
		} else {
			m.ID = id()
		}
		if m.ConversationID == "" {
			var err error
			m.ConversationID, err = conversationFor(ctx, tx, m)
			if err != nil {
				return r, err
			}
		}
		m = normalise(m)
		if m.Mailbox == "" {
			m.Mailbox = "Inbox"
		}
		if e = s.write(ctx, tx, m); e != nil {
			return r, e
		}
		r.Received++
	}
	if b.recentImportReady {
		if _, err := tx.ExecContext(ctx, "INSERT OR REPLACE INTO metadata VALUES(?,?)", recentImportKey+account, "1"); err != nil {
			return r, err
		}
	}
	if b.importComplete {
		if _, err := tx.ExecContext(ctx, "DELETE FROM metadata WHERE key=?", pendingImportKey+account); err != nil {
			return r, err
		}
	}
	_, e = tx.ExecContext(ctx, `INSERT INTO cursors VALUES(?,?) ON CONFLICT(account_id) DO UPDATE SET cursor=excluded.cursor`, account, b.Cursor)
	if e != nil {
		return r, e
	}
	return r, tx.Commit()
}
