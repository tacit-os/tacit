package backend

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"os"
	"strings"
	"time"

	jmap "git.sr.ht/~rockorager/go-jmap"
	"git.sr.ht/~rockorager/go-jmap/mail"
	"git.sr.ht/~rockorager/go-jmap/mail/email"
	"git.sr.ht/~rockorager/go-jmap/mail/emailsubmission"
	"git.sr.ht/~rockorager/go-jmap/mail/identity"
	"git.sr.ht/~rockorager/go-jmap/mail/mailbox"
)

const fastmailSession = "https://api.fastmail.com/jmap/session"
const jmapRemotePrefix = "jmap:"

type jmapTransport struct {
	origin *url.URL
	token  string
	base   http.RoundTripper
}

func (t jmapTransport) RoundTrip(req *http.Request) (*http.Response, error) {
	if req.URL.Scheme != t.origin.Scheme || req.URL.Host != t.origin.Host || req.URL.User != nil {
		return nil, errors.New("JMAP endpoint has an unexpected origin")
	}
	req = req.Clone(req.Context())
	req.Header.Set("Authorization", "Bearer "+t.token)
	return t.base.RoundTrip(req)
}

type jmapMailbox struct {
	client  *jmap.Client
	account jmap.ID
}

func openJMAP(ctx context.Context, endpoint, token string) (*jmapMailbox, error) {
	origin, err := url.Parse(endpoint)
	if err != nil {
		return nil, err
	}
	client := &jmap.Client{
		SessionEndpoint: endpoint,
		HttpClient: &http.Client{
			Transport:     jmapTransport{origin: origin, token: token, base: http.DefaultTransport},
			Timeout:       25 * time.Second,
			CheckRedirect: func(*http.Request, []*http.Request) error { return http.ErrUseLastResponse },
		},
	}
	if err := client.Authenticate(); err != nil {
		return nil, err
	}
	account := client.Session.PrimaryAccounts[mail.URI]
	if account == "" {
		return nil, errors.New("JMAP session has no primary mail account")
	}
	return &jmapMailbox{client: client, account: account}, nil
}

func jmapCall[T any](ctx context.Context, m *jmapMailbox, method jmap.Method) (T, error) {
	var empty T
	req := &jmap.Request{Context: ctx}
	call := req.Invoke(method)
	response, err := m.client.Do(req)
	if err != nil {
		return empty, err
	}
	for _, item := range response.Responses {
		if item.CallID == call {
			if value, ok := item.Args.(T); ok {
				return value, nil
			}
			if item.Name == "error" {
				if failure, ok := item.Args.(*jmap.MethodError); ok {
					return empty, fmt.Errorf("%s refused: %s", method.Name(), failure.Type)
				}
			}
		}
	}
	return empty, fmt.Errorf("missing response for %s", method.Name())
}

func (m *jmapMailbox) identities(ctx context.Context) ([]*identity.Identity, error) {
	response, err := jmapCall[*identity.GetResponse](ctx, m, &identity.Get{Account: m.account})
	if err != nil {
		return nil, err
	}
	return response.List, nil
}

func (m *jmapMailbox) folders(ctx context.Context) (map[mailbox.Role]jmap.ID, error) {
	response, err := jmapCall[*mailbox.GetResponse](ctx, m, &mailbox.Get{Account: m.account, Properties: []string{"id", "role"}})
	if err != nil {
		return nil, err
	}
	folders := make(map[mailbox.Role]jmap.ID)
	for _, folder := range response.List {
		if folder.Role != "" {
			folders[folder.Role] = folder.ID
		}
	}
	return folders, nil
}

type jmapCursor struct {
	State       string
	QueryState  string
	Position    int64
	Imported    bool
	Cutoff      *time.Time
	RecentReady bool
	// MailboxTotal is how many messages the whole mailbox held when the first import began.
	MailboxTotal int `json:",omitempty"`
}

func (m *jmapMailbox) receive(ctx context.Context, cursor string) (Batch, error) {
	return m.receivePage(ctx, cursor, false, nil)
}

func (m *jmapMailbox) receivePage(ctx context.Context, cursor string, staged bool, progress func(int, int)) (Batch, error) {
	var state jmapCursor
	if cursor != "0" && cursor != "" {
		if err := json.Unmarshal([]byte(cursor), &state); err != nil {
			return Batch{}, err
		}
	}

	if staged && state.Cutoff == nil && state.State == "" {
		cutoff := time.Now().UTC().AddDate(-initialImportYears, 0, 0).Truncate(time.Second)
		state.Cutoff = &cutoff
	}

	const pageSize = 10
	var ids []jmap.ID
	var removed []jmap.ID
	var more bool
	var recentReady bool
	var saved, total int
	if state.Imported {
		changes, err := jmapCall[*email.ChangesResponse](ctx, m, &email.Changes{
			Account: m.account, SinceState: state.State, MaxChanges: pageSize,
		})
		if err != nil {
			return Batch{}, err
		}
		ids = append(changes.Created, changes.Updated...)
		removed = changes.Destroyed
		state.State, more = changes.NewState, changes.HasMoreChanges
	} else {
		if state.State == "" {
			sample, err := jmapCall[*email.GetResponse](ctx, m, &email.Get{Account: m.account, Properties: []string{"id"}, IDs: []jmap.ID{"unavailable"}})
			if err != nil {
				return Batch{}, err
			}
			state.State = sample.State
		}
		if progress != nil && state.Cutoff != nil && !state.RecentReady && state.MailboxTotal == 0 {
			// Each folder knows how many messages it holds; mail rarely sits in more than one of them.
			folders, err := jmapCall[*mailbox.GetResponse](ctx, m, &mailbox.Get{Account: m.account, Properties: []string{"totalEmails"}})
			if err != nil {
				return Batch{}, err
			}
			for _, folder := range folders.List {
				state.MailboxTotal += int(folder.TotalEmails)
			}
		}
		query := &email.Query{Account: m.account, Position: state.Position, Limit: pageSize,
			Sort: []*email.SortComparator{{Property: "receivedAt"}}, CalculateTotal: progress != nil}
		if state.Cutoff != nil {
			filter := &email.FilterCondition{}
			if state.RecentReady {
				filter.Before = state.Cutoff
			} else {
				after := state.Cutoff.Add(-time.Second)
				filter.After = &after
			}
			query.Filter = filter
		}
		page, err := jmapCall[*email.QueryResponse](ctx, m, query)
		if err != nil {
			return Batch{}, err
		}
		if state.Position != 0 && state.QueryState != page.QueryState {
			query.Position = 0
			page, err = jmapCall[*email.QueryResponse](ctx, m, query)
			if err != nil {
				return Batch{}, err
			}
			state.Position = 0
		}
		ids = page.IDs
		state.QueryState = page.QueryState
		state.Position += int64(len(ids))
		saved, total = int(state.Position), int(page.Total)
		if state.Cutoff != nil && !state.RecentReady && len(ids) == 0 {
			state.RecentReady, recentReady = true, true
			state.Position, state.QueryState = 0, ""
		} else {
			state.Imported = len(ids) == 0
		}
		more = !state.Imported
	}
	raw, err := json.Marshal(state)
	if err != nil {
		return Batch{}, err
	}
	batch := Batch{Cursor: string(raw), HasMore: more}
	if state.Cutoff != nil {
		batch.recentImportReady = recentReady
		batch.importComplete = state.Imported
		if progress != nil && !state.Imported && !recentReady {
			batch.progressSaved, batch.progressTotal = saved, total
			batch.hasImportProgress = true
			batch.mailboxTotal = state.MailboxTotal
		}
	}
	for _, remoteID := range removed {
		batch.Removed = append(batch.Removed, "jmap:"+string(remoteID))
	}
	if len(ids) == 0 {
		return batch, nil
	}
	folders, err := m.folders(ctx)
	if err != nil {
		return Batch{}, err
	}
	items, err := jmapCall[*email.GetResponse](ctx, m, &email.Get{Account: m.account, IDs: ids,
		Properties: []string{"id", "blobId", "mailboxIds", "keywords", "receivedAt"}})
	if err != nil {
		return Batch{}, err
	}
	for _, item := range items.List {
		if item.Keywords["$draft"] || (folders[mailbox.RoleDrafts] != "" && item.MailboxIDs[folders[mailbox.RoleDrafts]]) {
			continue
		}
		body, err := m.client.DownloadWithContext(ctx, m.account, item.BlobID)
		if err != nil {
			return Batch{}, err
		}
		message, err := ReadMIME(body)
		body.Close()
		if err != nil {
			return Batch{}, err
		}
		message.RemoteID = jmapRemotePrefix + string(item.ID)
		message.Mailbox = "Archive"
		for _, folder := range []struct {
			role mailbox.Role
			name string
		}{
			{mailbox.RoleTrash, "Trash"}, {mailbox.RoleJunk, "Spam"}, {mailbox.RoleInbox, "Inbox"}, {mailbox.RoleSent, "Sent"},
		} {
			if item.MailboxIDs[folders[folder.role]] {
				message.Mailbox = folder.name
				break
			}
		}
		if item.ReceivedAt != nil && message.Date.IsZero() {
			message.Date = *item.ReceivedAt
		}
		message.Unread = !item.Keywords["$seen"]
		message.Flagged = item.Keywords["$flagged"]
		batch.Messages = append(batch.Messages, message)
	}
	return batch, nil
}

func (m *jmapMailbox) uploadMessage(ctx context.Context, wire io.Reader) (jmap.ID, error) {
	endpoint := strings.ReplaceAll(m.client.Session.UploadURL, "{accountId}", url.PathEscape(string(m.account)))
	req, err := http.NewRequestWithContext(ctx, http.MethodPost, endpoint, wire)
	if err != nil {
		return "", err
	}
	req.Header.Set("Content-Type", "message/rfc822")
	res, err := m.client.HttpClient.Do(req)
	if err != nil {
		return "", err
	}
	defer res.Body.Close()
	var uploaded jmap.UploadResponse
	if (res.StatusCode != http.StatusOK && res.StatusCode != http.StatusCreated) ||
		json.NewDecoder(io.LimitReader(res.Body, 64<<10)).Decode(&uploaded) != nil || uploaded.ID == "" {
		return "", errors.New("JMAP server refused the message upload")
	}
	return uploaded.ID, nil
}

func (m *jmapMailbox) send(ctx context.Context, store *Store, account Account, message Message) (Receipt, error) {
	if !strings.EqualFold(message.From.Email, account.Email) {
		return Receipt{}, ErrInvalid
	}
	identities, err := m.identities(ctx)
	if err != nil {
		return Receipt{}, err
	}
	var sender jmap.ID
	for _, candidate := range identities {
		if strings.EqualFold(candidate.Email, account.Email) {
			sender = candidate.ID
			break
		}
	}
	folders, err := m.folders(ctx)
	if err != nil {
		return Receipt{}, err
	}
	drafts, sent := folders[mailbox.RoleDrafts], folders[mailbox.RoleSent]
	if sender == "" || drafts == "" || sent == "" {
		return Receipt{}, errors.New("JMAP server requires a matching identity and Drafts and Sent folders")
	}
	wire, err := os.CreateTemp("", "grammad-jmap-*")
	if err != nil {
		return Receipt{}, err
	}
	defer os.Remove(wire.Name())
	defer wire.Close()
	if err := store.WriteMessageMIME(ctx, wire, message); err != nil {
		return Receipt{}, err
	}
	if _, err := wire.Seek(0, 0); err != nil {
		return Receipt{}, err
	}
	blob, err := m.uploadMessage(ctx, wire)
	if err != nil {
		return Receipt{}, err
	}
	imported, err := jmapCall[*email.ImportResponse](ctx, m, &email.Import{Account: m.account,
		Emails: map[string]*email.EmailImport{"draft": {BlobID: blob,
			MailboxIDs: map[jmap.ID]bool{drafts: true}, Keywords: map[string]bool{"$draft": true, "$seen": true}}},
	})
	if err != nil {
		return Receipt{}, err
	}
	draft := imported.Created["draft"]
	if draft == nil {
		return Receipt{}, errors.New("JMAP server did not import the outgoing message")
	}
	envelope := &emailsubmission.Envelope{MailFrom: &emailsubmission.Address{Email: message.From.Email}}
	for _, group := range [][]Address{message.To, message.Cc, message.Bcc} {
		for _, address := range group {
			envelope.RcptTo = append(envelope.RcptTo, &emailsubmission.Address{Email: address.Email})
		}
	}
	submitted, err := jmapCall[*emailsubmission.SetResponse](ctx, m, &emailsubmission.Set{
		Account: m.account,
		Create:  map[jmap.ID]*emailsubmission.EmailSubmission{"send": {IdentityID: sender, EmailID: draft.ID, Envelope: envelope}},
		OnSuccessUpdateEmail: map[jmap.ID]jmap.Patch{"#send": {
			"mailboxIds": map[jmap.ID]bool{sent: true}, "keywords/$draft": nil,
		}},
	})
	if err != nil {
		return Receipt{}, fmt.Errorf("%w: JMAP submission response unavailable", ErrDeliveryUncertain)
	}
	if submitted.Created["send"] == nil {
		return Receipt{}, errors.New("JMAP server rejected the submission")
	}
	return Receipt{RemoteID: jmapRemotePrefix + string(draft.ID), SentAt: time.Now().UTC()}, nil
}
