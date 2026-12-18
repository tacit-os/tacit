package backend

import (
	"context"
	"database/sql"
	"encoding/hex"
	"encoding/json"
	"errors"
	"log"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"time"
)

const (
	OfflineIMAP  = "offline-imap"
	stoppingIMAP = "stopping-imap"
	removingIMAP = "removing-imap"
)

// Retained mail is visible again when the account is reconnected. Naming the visible accounts, rather than leaving
// out the hidden ones, lets a list across all accounts (such as the saved drafts) use the mailbox index instead of
// reading every message.
const visibleMailAccount = "account_id IN (SELECT id FROM accounts WHERE provider NOT IN ('offline-imap','stopping-imap','removing-imap'))"

type DisconnectSummary struct {
	Drafts    int `json:"drafts"`
	Waiting   int `json:"waiting"`
	Uncertain int `json:"uncertain"`
}

func (m *ManagedAccounts) DisconnectSummary(ctx context.Context, id string) (DisconnectSummary, error) {
	a, err := m.store.Account(ctx, id)
	if err != nil {
		return DisconnectSummary{}, err
	}
	switch a.Provider {
	case ManagedIMAP, ManagedJMAP, OfflineIMAP, stoppingIMAP, removingIMAP:
	default:
		return DisconnectSummary{}, ErrInvalid
	}
	var v DisconnectSummary
	err = m.store.db.QueryRowContext(ctx, `SELECT
        (SELECT count(*) FROM messages WHERE account_id=? AND mailbox='Drafts'),
        count(CASE WHEN o.state IN ('queued','failed','sending') THEN 1 END),
        count(CASE WHEN o.state='uncertain' THEN 1 END)
        FROM outbox o JOIN messages m ON m.id=o.message_id WHERE m.account_id=?`, id, id).
		Scan(&v.Drafts, &v.Waiting, &v.Uncertain)
	return v, err
}

// DisconnectInternetAccount signs an account out. Removing it also hides its mail at once and clears the local copy
// away in the background.
func (s *Service) DisconnectInternetAccount(ctx context.Context, m *ManagedAccounts, id string, remove bool) error {
	s.syncStateMu.Lock()
	if s.disconnecting[id] {
		s.syncStateMu.Unlock()
		return ErrConflict
	}
	if s.disconnecting == nil {
		s.disconnecting = make(map[string]bool)
	}
	s.disconnecting[id] = true
	if cancel := s.cancelSyncs[id]; cancel != nil {
		cancel()
	}
	s.syncStateMu.Unlock()
	defer func() {
		s.syncStateMu.Lock()
		delete(s.disconnecting, id)
		s.syncStateMu.Unlock()
	}()

	lock := s.syncLock(id)
	lock.Lock()
	defer lock.Unlock()
	s.flushMu.Lock()
	defer s.flushMu.Unlock()
	m.mu.Lock()
	defer m.mu.Unlock()

	a, err := m.store.Account(ctx, id)
	if err != nil {
		return err
	}
	switch a.Provider {
	case ManagedIMAP, ManagedJMAP, stoppingIMAP, OfflineIMAP:
	case removingIMAP:
		if !remove {
			return ErrConflict
		}
	default:
		return ErrInvalid
	}
	if a.Provider == ManagedIMAP || a.Provider == ManagedJMAP {
		next := stoppingIMAP
		if remove {
			next = removingIMAP
		}
		if err := m.store.stopInternetAccount(ctx, id, next); err != nil {
			return err
		}
	}
	if a.Provider == ManagedIMAP || a.Provider == ManagedJMAP || a.Provider == stoppingIMAP || a.Provider == removingIMAP {
		if err := m.disconnectAccountCredential(ctx, id); err != nil {
			return ErrCredentialStore
		}
	}
	if remove {
		// The account and its mail are hidden at once; the local copy is cleared away in the background.
		if _, err := m.store.db.ExecContext(ctx, "UPDATE accounts SET provider=? WHERE id=?", removingIMAP, id); err != nil {
			return err
		}
		m.store.wakeRemovals()
		return nil
	}
	_, err = m.store.db.ExecContext(ctx, "UPDATE accounts SET provider=? WHERE id=?", OfflineIMAP, id)
	return err
}

func (s *Store) stopInternetAccount(ctx context.Context, account, next string) error {
	tx, err := s.db.BeginTx(ctx, nil)
	if err != nil {
		return err
	}
	defer tx.Rollback()
	if _, err := tx.ExecContext(ctx, "UPDATE accounts SET provider=? WHERE id=?", next, account); err != nil {
		return err
	}
	rows, err := tx.QueryContext(ctx, `SELECT message_id FROM outbox
        WHERE state IN ('queued','failed') AND message_id IN (SELECT id FROM messages WHERE account_id=?)`, account)
	if err != nil {
		return err
	}
	ids, err := collectStrings(rows)
	if err != nil {
		return err
	}
	for _, id := range ids {
		message, err := read(ctx, tx, id)
		if err != nil {
			return err
		}
		message.Mailbox = "Drafts"
		if err := s.write(ctx, tx, message); err != nil {
			return err
		}
		if _, err := tx.ExecContext(ctx, "UPDATE outbox SET state='cancelled' WHERE message_id=? AND state IN ('queued','failed')", id); err != nil {
			return err
		}
	}
	return tx.Commit()
}

func collectStrings(rows *sql.Rows) ([]string, error) {
	defer rows.Close()
	var values []string
	for rows.Next() {
		var value string
		if err := rows.Scan(&value); err != nil {
			return nil, err
		}
		values = append(values, value)
	}
	return values, rows.Err()
}

// removeAccounts clears away the local copy of every account being removed. The account is hidden from the first
// moment, so this goes in small steps, each its own transaction: the app goes on reading and syncing in between, and
// a removal cut short by a restart goes on from where it stopped.
func (s *Store) removeAccounts(ctx context.Context) error {
	rows, err := s.db.QueryContext(ctx, "SELECT id FROM accounts WHERE provider=?", removingIMAP)
	if err != nil {
		return err
	}
	ids, err := collectStrings(rows)
	if err != nil {
		return err
	}
	for _, id := range ids {
		if err := s.removeAccount(ctx, id); err != nil {
			return err
		}
	}
	return nil
}

const removalBatch = 200

func (s *Store) removeAccount(ctx context.Context, account string) error {
	imageScope, _ := json.Marshal([]string{account})
	stopped := false
	if err := s.removalStep(ctx, func(tx *sql.Tx) error {
		var err error
		if stopped, err = removalStopped(ctx, tx, account); err != nil || stopped {
			return err
		}
		for _, deletion := range []struct{ query, value string }{
			{`DELETE FROM metadata WHERE key GLOB 'trash-undo:*' AND
			  EXISTS (SELECT 1 FROM json_each(metadata.value) j JOIN messages m ON j.key=m.id WHERE m.account_id=?)`, account},
			{"DELETE FROM metadata WHERE instr(key,?)=1", "image-policy:" + string(imageScope[:len(imageScope)-1]) + ","},
			{"DELETE FROM metadata WHERE instr(key,?)=1", ignoredIMAPPrefix + account + ":"},
			{"DELETE FROM outbox WHERE message_id IN (SELECT id FROM messages WHERE account_id=?)", account},
			{"DELETE FROM cursors WHERE account_id=?", account},
			{"DELETE FROM metadata WHERE key=?", pendingImportKey + account},
			{"DELETE FROM metadata WHERE key=?", recentImportKey + account},
			{"DELETE FROM metadata WHERE key=?", gmailImportKey + account},
			{"DELETE FROM metadata WHERE key=?", gmailHistoryKey + account},
			{"DELETE FROM metadata WHERE key=?", imapFolderSettingsKey + account},
			{"DELETE FROM metadata WHERE key=?", "imap-sync-snapshot:" + account},
		} {
			if _, err := tx.ExecContext(ctx, deletion.query, deletion.value); err != nil {
				return err
			}
		}
		return nil
	}); err != nil || stopped {
		return err
	}

	indexed, err := s.searchEntries(ctx, account)
	if err != nil {
		return err
	}
	for {
		removed, stopped, err := s.removeMessageBatch(ctx, account, indexed)
		if err != nil || stopped {
			return err
		}
		if removed == 0 {
			break
		}
	}

	// Persist the digests before deleting the records, so a removal cut short still finds the files to delete.
	if err := s.removalStep(ctx, func(tx *sql.Tx) error {
		var err error
		if stopped, err = removalStopped(ctx, tx, account); err != nil || stopped {
			return err
		}
		if _, err := tx.ExecContext(ctx, `INSERT OR IGNORE INTO metadata(key,value)
			SELECT ?,json_group_array(DISTINCT digest) FROM attachments WHERE account_id=?`, "account-removal:"+account, account); err != nil {
			return err
		}
		_, err = tx.ExecContext(ctx, "DELETE FROM attachments WHERE account_id=?", account)
		return err
	}); err != nil || stopped {
		return err
	}
	return s.finishInternetRemoval(ctx, account)
}

// searchEntries finds where each message of the account stands in the search index.
func (s *Store) searchEntries(ctx context.Context, account string) (map[string][]any, error) {
	rows, err := s.db.QueryContext(ctx, `SELECT message_id,search_row FROM message_search_rows
		WHERE message_id IN (SELECT id FROM messages WHERE account_id=?)`, account)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	indexed := map[string][]any{}
	for rows.Next() {
		var id string
		var rowID int64
		if err := rows.Scan(&id, &rowID); err != nil {
			return nil, err
		}
		indexed[id] = append(indexed[id], rowID)
	}
	return indexed, rows.Err()
}

// removeMessageBatch takes some of the account's messages away together with their search entries, so whatever is
// still here when the account is signed in to again is complete and its import goes on with it. It stops when the
// account was signed in to again.
func (s *Store) removeMessageBatch(ctx context.Context, account string, indexed map[string][]any) (int, bool, error) {
	removed, stopped := 0, false
	err := s.removalStep(ctx, func(tx *sql.Tx) error {
		var err error
		if stopped, err = removalStopped(ctx, tx, account); err != nil || stopped {
			return err
		}
		rows, err := tx.QueryContext(ctx, "SELECT id FROM messages WHERE account_id=? LIMIT ?", account, removalBatch)
		if err != nil {
			return err
		}
		ids, err := collectStrings(rows)
		if err != nil || len(ids) == 0 {
			return err
		}
		// The mail of an account being removed is in no list any more, so taking it away changes none: the list
		// version stays as it was. Otherwise every step would make the app start its list over, and a long removal
		// would keep it from ever loading one.
		var generation int64
		if err := tx.QueryRowContext(ctx, "SELECT value FROM message_list_generation WHERE id=1").Scan(&generation); err != nil {
			return err
		}
		var entries, messages []any
		for _, id := range ids {
			entries = append(entries, indexed[id]...)
			messages = append(messages, id)
		}
		if len(entries) > 0 {
			if _, err := tx.ExecContext(ctx, "DELETE FROM search WHERE rowid IN (?"+strings.Repeat(",?", len(entries)-1)+")", entries...); err != nil {
				return err
			}
		}
		if _, err := tx.ExecContext(ctx, "DELETE FROM messages WHERE id IN (?"+strings.Repeat(",?", len(messages)-1)+")", messages...); err != nil {
			return err
		}
		removed = len(ids)
		_, err = tx.ExecContext(ctx, "UPDATE message_list_generation SET value=? WHERE id=1", generation)
		return err
	})
	return removed, stopped, err
}

// removalStopped says whether the account was signed in to again while it was being cleared away: then what is left
// of it stays.
func removalStopped(ctx context.Context, tx *sql.Tx, account string) (bool, error) {
	var provider string
	err := tx.QueryRowContext(ctx, "SELECT provider FROM accounts WHERE id=?", account).Scan(&provider)
	if errors.Is(err, sql.ErrNoRows) {
		return true, nil
	}
	return provider != removingIMAP, err
}

// removalStep runs one short transaction and then leaves the database to the app for a moment.
func (s *Store) removalStep(ctx context.Context, step func(*sql.Tx) error) error {
	tx, err := s.db.BeginTx(ctx, nil)
	if err != nil {
		return err
	}
	defer tx.Rollback()
	if err := step(tx); err != nil {
		return err
	}
	if err := tx.Commit(); err != nil {
		return err
	}
	pause := time.NewTimer(20 * time.Millisecond)
	defer pause.Stop()
	select {
	case <-ctx.Done():
		return ctx.Err()
	case <-pause.C:
		return nil
	}
}

// wakeRemovals starts clearing away the accounts being removed, unless that is already under way.
func (s *Store) wakeRemovals() {
	select {
	case s.removals <- struct{}{}:
	default:
	}
}

func (s *Store) runAccountRemovals(ctx context.Context) {
	defer close(s.removalsDone)
	retry := time.NewTimer(0)
	defer retry.Stop()
	for {
		select {
		case <-ctx.Done():
			return
		case <-s.removals:
		case <-retry.C:
		}
		if err := s.removeAccounts(ctx); err != nil && ctx.Err() == nil {
			log.Printf("account removal stopped and will try again: %v", err)
			retry.Reset(time.Minute)
		}
	}
}

func (s *Store) finishInternetRemoval(ctx context.Context, account string) error {
	tx, err := s.db.BeginTx(ctx, nil)
	if err != nil {
		return err
	}
	defer tx.Rollback()
	key := "account-removal:" + account
	var data string
	if err := tx.QueryRowContext(ctx, "SELECT value FROM metadata WHERE key=?", key).Scan(&data); err != nil {
		return err
	}
	var digests []string
	if err := json.Unmarshal([]byte(data), &digests); err != nil {
		return err
	}
	for _, digest := range digests {
		var inUse bool
		if err := tx.QueryRowContext(ctx, "SELECT EXISTS(SELECT 1 FROM attachments WHERE digest=?) OR EXISTS(SELECT 1 FROM remote_images WHERE digest=?)", digest, digest).Scan(&inUse); err != nil {
			return err
		}
		if inUse {
			continue
		}
		if decoded, err := hex.DecodeString(digest); err != nil || len(decoded) != 32 {
			return ErrInvalid
		}
		if err := os.Remove(filepath.Join(s.path+".blobs", digest)); err != nil && !errors.Is(err, os.ErrNotExist) {
			return err
		}
	}
	if _, err := tx.ExecContext(ctx, "DELETE FROM accounts WHERE id=? AND provider=?", account, removingIMAP); err != nil {
		return err
	}
	if _, err := tx.ExecContext(ctx, "DELETE FROM metadata WHERE key=?", key); err != nil {
		return err
	}
	return tx.Commit()
}

// describe says what an account can do and where it stands, so the UI reads that and never the provider.
func describe(a *Account) {
	switch a.Provider {
	case OfflineIMAP:
		a.State = "signed_out"
	case stoppingIMAP:
		a.State = "stopping"
	case removingIMAP:
		a.State = "removing"
	}
	switch {
	case a.CategoryProvider == "gmail":
		a.SignIn = "google"
	case a.Provider == ManagedJMAP:
		a.SignIn = "fastmail"
	case a.Provider == ManagedIMAP || a.State != "":
		a.SignIn = "password"
	}
	a.AtProvider = a.Provider == ManagedIMAP || a.Provider == ManagedJMAP || a.Provider == "imap-smtp" || a.State != ""
	a.ProviderSignature = a.Provider == ManagedJMAP
	if a.CategoryProvider == "gmail" {
		a.Categories = slices.Clone(inboxCategories)
	}
}
