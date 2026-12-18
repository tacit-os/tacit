package backend

import (
	"bytes"
	"context"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"testing"
	"time"
)

func TestDisconnectKeepsDraftsAndStopsQueuedDelivery(t *testing.T) {
	store, _, service := openTest(t)
	manager, account := disconnectFixture(t, store)
	draft := disconnectDraft(t, store, account, "keep me")
	job, err := store.Queue(ctx, draft.ID, "queued-before-disconnect")
	if err != nil {
		t.Fatal(err)
	}
	summary, err := manager.DisconnectSummary(ctx, account)
	if err != nil || summary.Waiting != 1 {
		t.Fatalf("summary: %+v, %v", summary, err)
	}
	if err := service.DisconnectInternetAccount(ctx, manager, account, false); err != nil {
		t.Fatal(err)
	}
	saved, err := store.Get(ctx, draft.ID)
	if err != nil || saved.Mailbox != "Drafts" {
		t.Fatalf("kept message: %s, %v", saved.Mailbox, err)
	}
	oldJob, err := store.Job(ctx, job.ID)
	if err != nil || oldJob.State != "cancelled" {
		t.Fatalf("old job: %s, %v", oldJob.State, err)
	}
	if _, err := store.Queue(ctx, draft.ID, "offline-send"); !errors.Is(err, ErrConflict) {
		t.Fatalf("offline queue: %v", err)
	}
	a, err := store.Account(ctx, account)
	if err != nil || a.Provider != OfflineIMAP {
		t.Fatalf("account state: %s, %v", a.Provider, err)
	}
	if retained, _ := manager.secrets.Get(ctx, account); len(retained) != 0 {
		t.Fatal("credential remained after disconnect")
	}
}

func TestDisconnectRemovesOnlyTargetAccountAndUnsharedBlobs(t *testing.T) {
	store, _, service := openTest(t)
	manager, account := disconnectFixture(t, store)
	shared := []byte("shared-by-two-accounts")
	unique := []byte("unique-to-removed-account")
	other := disconnectDraft(t, store, "work", string(shared))
	targetShared := disconnectDraft(t, store, account, string(shared))
	targetUnique := disconnectDraft(t, store, account, string(unique))
	_, digest, err := attachment(ctx, store.db, account, targetUnique.Attachments[0].ID)
	if err != nil {
		t.Fatal(err)
	}
	if _, err := store.Queue(ctx, targetShared.ID, "queued-before-removal"); err != nil {
		t.Fatal(err)
	}
	if err := service.DisconnectInternetAccount(ctx, manager, account, true); err != nil {
		t.Fatal(err)
	}
	waitForRemoval(t, store, account)
	for _, id := range []string{targetShared.ID, targetUnique.ID} {
		if _, err := store.Get(ctx, id); !errors.Is(err, ErrNotFound) {
			t.Fatalf("target message remains: %v", err)
		}
	}
	if _, err := store.Account(ctx, account); !errors.Is(err, ErrNotFound) {
		t.Fatalf("target account remains: %v", err)
	}
	if _, err := os.Stat(filepath.Join(store.path+".blobs", digest)); !errors.Is(err, os.ErrNotExist) {
		t.Fatalf("unique attachment remains: %v", err)
	}
	readAttachment(t, store, other.ID, other.Attachments[0].ID, shared)
}

// waitForRemoval waits until the background has cleared the removed account away.
func waitForRemoval(t *testing.T, store *Store, account string) {
	t.Helper()
	deadline := time.Now().Add(10 * time.Second)
	for {
		if _, err := store.Account(ctx, account); errors.Is(err, ErrNotFound) {
			return
		} else if err != nil {
			t.Fatal(err)
		}
		if time.Now().After(deadline) {
			t.Fatal("the removed account was not cleared away")
		}
		time.Sleep(20 * time.Millisecond)
	}
}

func disconnectFixture(t *testing.T, store *Store) (*ManagedAccounts, string) {
	t.Helper()
	account := "managed-imap-mail@example.test"
	if _, err := store.db.ExecContext(ctx, "INSERT INTO accounts(id,name,email,provider) VALUES(?,?,?,?)",
		account, "Test account", "mail@example.test", ManagedIMAP); err != nil {
		t.Fatal(err)
	}
	return NewManagedAccounts(store, setupSecrets{items: map[string][]byte{account: []byte("fixture")}}), account
}

func disconnectDraft(t *testing.T, store *Store, account, content string) Message {
	t.Helper()
	uploaded, err := store.UploadAttachment(ctx, account, "note.txt", "text/plain", bytes.NewBufferString(content), int64(len(content)))
	if err != nil {
		t.Fatal(err)
	}
	m, err := store.SaveDraft(ctx, Message{AccountID: account, Subject: "test", BodyText: content,
		To: []Address{{Email: "recipient@example.test"}}, Attachments: []Attachment{{ID: uploaded.ID}}})
	if err != nil {
		t.Fatal(err)
	}
	return m
}

type blockingSyncProvider struct {
	Provider
	started chan struct{}
}

func (p blockingSyncProvider) Receive(ctx context.Context, _ Account, _ string) (Batch, error) {
	close(p.started)
	<-ctx.Done()
	return Batch{}, ctx.Err()
}

func TestRemoveLocalMailCancelsActiveSync(t *testing.T) {
	store, _, _ := openTest(t)
	manager, account := disconnectFixture(t, store)
	if _, err := store.db.ExecContext(ctx, "UPDATE accounts SET provider=? WHERE id=?", OfflineIMAP, account); err != nil {
		t.Fatal(err)
	}
	p := blockingSyncProvider{started: make(chan struct{})}
	service := NewService(store, p)
	syncCtx, cancel := context.WithCancel(ctx)
	defer cancel()
	synced := make(chan error, 1)
	go func() {
		_, err := service.Sync(syncCtx, account)
		synced <- err
	}()
	select {
	case <-p.started:
	case <-time.After(3 * time.Second):
		t.Fatal("sync never reached the provider")
	}
	removed := make(chan error, 1)
	go func() { removed <- service.DisconnectInternetAccount(ctx, manager, account, true) }()
	select {
	case err := <-removed:
		if err != nil {
			t.Fatal(err)
		}
	case <-time.After(3 * time.Second):
		t.Fatal("removal waited for an active sync to finish")
	}
	if err := <-synced; !errors.Is(err, context.Canceled) {
		t.Fatalf("sync returned %v", err)
	}
	waitForRemoval(t, store, account)
}

// The mail of a removed account is gone from every list the moment the removal returns, and clearing the local copy
// away goes on after a restart.
func TestRemovedAccountIsHiddenAtOnceAndClearedAfterARestart(t *testing.T) {
	path := filepath.Join(t.TempDir(), "mail.sqlite")
	store, err := Open(path)
	if err != nil {
		t.Fatal(err)
	}
	if err := store.Seed(ctx); err != nil {
		t.Fatal(err)
	}
	manager, account := disconnectFixture(t, store)
	for i := range 3 * removalBatch / 2 {
		if _, err := store.SaveDraft(ctx, Message{AccountID: account, Subject: fmt.Sprintf("Removed %d", i),
			BodyText: "needle", To: []Address{{Email: "recipient@example.test"}}}); err != nil {
			t.Fatal(err)
		}
	}
	// Stop the background so the restart below finds the removal unfinished.
	store.removalsCancel()
	<-store.removalsDone
	service := NewService(store, &MockProvider{Store: store})
	if err := service.DisconnectInternetAccount(ctx, manager, account, true); err != nil {
		t.Fatal(err)
	}
	page, err := store.List(ctx, Query{Mailbox: "Drafts", Limit: 100})
	if err != nil {
		t.Fatal(err)
	}
	found, err := store.List(ctx, Query{Search: "needle", Limit: 100})
	if err != nil {
		t.Fatal(err)
	}
	for _, m := range append(page.Messages, found.Messages...) {
		if m.AccountID == account {
			t.Fatal("the removed account's mail is still listed")
		}
	}
	var left int
	if err := store.db.QueryRowContext(ctx, "SELECT count(*) FROM messages WHERE account_id=?", account).Scan(&left); err != nil || left == 0 {
		t.Fatalf("the background was stopped, yet %d messages are left (%v)", left, err)
	}
	if err := store.Close(); err != nil {
		t.Fatal(err)
	}

	store, err = Open(path)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { store.Close() })
	waitForRemoval(t, store, account)
	var rest int
	if err := store.db.QueryRowContext(ctx, `SELECT
		(SELECT count(*) FROM messages WHERE account_id=?) + (SELECT count(*) FROM search WHERE content MATCH 'needle')`,
		account).Scan(&rest); err != nil || rest != 0 {
		t.Fatalf("%d rows of the removed account are left (%v)", rest, err)
	}
}

// One account blocks while it syncs; the others pass through to the mock provider.
type oneBlockingAccount struct {
	*MockProvider
	account string
	started chan struct{}
}

func (p oneBlockingAccount) Receive(ctx context.Context, a Account, cursor string) (Batch, error) {
	if a.ID != p.account {
		return p.MockProvider.Receive(ctx, a, cursor)
	}
	close(p.started)
	<-ctx.Done()
	return Batch{}, ctx.Err()
}

func TestLongImportOfOneAccountDoesNotHoldUpAnother(t *testing.T) {
	store, mock, _ := openTest(t)
	p := oneBlockingAccount{MockProvider: mock, account: "work", started: make(chan struct{})}
	service := NewService(store, p)
	importCtx, cancel := context.WithCancel(ctx)
	defer cancel()
	imported := make(chan error, 1)
	go func() {
		_, err := service.Sync(importCtx, "work")
		imported <- err
	}()
	select {
	case <-p.started:
	case <-time.After(3 * time.Second):
		t.Fatal("the import never reached the provider")
	}
	synced := make(chan error, 1)
	go func() {
		_, err := service.Sync(ctx, "personal")
		synced <- err
	}()
	select {
	case err := <-synced:
		if err != nil {
			t.Fatal(err)
		}
	case <-time.After(3 * time.Second):
		t.Fatal("the other account waited for the import to finish")
	}
	cancel()
	if err := <-imported; !errors.Is(err, context.Canceled) {
		t.Fatalf("import returned %v", err)
	}
}

// The saved drafts of all accounts are read through the mailbox index; reading every message made them miss the
// app's deadline on a large cache that had just started.
func TestDraftsOfAllAccountsUseTheMailboxIndex(t *testing.T) {
	store, _, _ := openTest(t)
	rows, err := store.db.QueryContext(ctx, `EXPLAIN QUERY PLAN SELECT payload FROM messages WHERE `+visibleMailAccount+
		` AND mailbox=? ORDER BY date DESC,id DESC LIMIT 100`, "Drafts")
	if err != nil {
		t.Fatal(err)
	}
	defer rows.Close()
	var plan []string
	for rows.Next() {
		var id, parent, unused int
		var detail string
		if err := rows.Scan(&id, &parent, &unused, &detail); err != nil {
			t.Fatal(err)
		}
		plan = append(plan, detail)
	}
	if !slices.ContainsFunc(plan, func(step string) bool { return strings.Contains(step, "messages USING INDEX mailbox_idx") }) {
		t.Fatalf("drafts are not read through the mailbox index: %q", plan)
	}
}

// A list the app is reading page by page stays readable while a removed account is cleared away: its mail was in no
// list already, so taking it away does not make the app start the list over.
func TestClearingARemovedAccountKeepsListsReadable(t *testing.T) {
	store, mock, _ := openTest(t)
	manager, account := disconnectFixture(t, store)
	for i := range removalBatch + 10 {
		if _, err := store.SaveDraft(ctx, Message{AccountID: account, Subject: fmt.Sprintf("Removed %d", i),
			To: []Address{{Email: "recipient@example.test"}}}); err != nil {
			t.Fatal(err)
		}
	}
	store.removalsCancel()
	<-store.removalsDone
	service := NewService(store, mock)
	if err := service.DisconnectInternetAccount(ctx, manager, account, true); err != nil {
		t.Fatal(err)
	}
	first, err := store.ListView(ctx, ViewQuery{Query: Query{Mailbox: "Inbox", Limit: 1}})
	if err != nil {
		t.Fatal(err)
	}
	if err := store.removeAccounts(ctx); err != nil {
		t.Fatal(err)
	}
	if _, err := store.Account(ctx, account); !errors.Is(err, ErrNotFound) {
		t.Fatalf("account remains: %v", err)
	}
	if _, err := store.ListView(ctx, ViewQuery{Query: Query{Mailbox: "Inbox", Limit: 1, Offset: 1},
		Generation: first.Generation}); err != nil {
		t.Fatalf("the next page was refused after clearing the account away: %v", err)
	}
}

// Signing in again to an account still being cleared away brings back what is left of it, complete with its search
// entries, and the clearing stops; the import then fetches only the rest.
func TestSigningInAgainKeepsWhatIsLeftOfARemovedAccount(t *testing.T) {
	store, mock, _ := openTest(t)
	manager, account := disconnectFixture(t, store)
	const total = 2*removalBatch + 10
	for i := range total {
		if _, err := store.SaveDraft(ctx, Message{AccountID: account, Subject: fmt.Sprintf("Kept %d", i),
			BodyText: "quokka", To: []Address{{Email: "recipient@example.test"}}}); err != nil {
			t.Fatal(err)
		}
	}
	store.removalsCancel()
	<-store.removalsDone
	if err := NewService(store, mock).DisconnectInternetAccount(ctx, manager, account, true); err != nil {
		t.Fatal(err)
	}
	indexed, err := store.searchEntries(ctx, account)
	if err != nil {
		t.Fatal(err)
	}
	if removed, stopped, err := store.removeMessageBatch(ctx, account, indexed); err != nil || stopped || removed != removalBatch {
		t.Fatalf("first step removed %d (stopped %v): %v", removed, stopped, err)
	}

	previous, err := store.Account(ctx, account)
	if err != nil || previous.Provider != removingIMAP {
		t.Fatalf("account before signing in again: %+v, %v", previous, err)
	}
	if err := store.saveManagedAccount(ctx, Account{ID: account, Name: previous.Name, Email: previous.Email,
		Provider: ManagedIMAP, ImportPending: true}); err != nil {
		t.Fatal(err)
	}
	if err := store.removeAccount(ctx, account); err != nil {
		t.Fatal(err)
	}

	back, err := store.Account(ctx, account)
	if err != nil || back.Provider != ManagedIMAP || !back.ImportPending {
		t.Fatalf("account after signing in again: %+v, %v", back, err)
	}
	var left, searchable int
	if err := store.db.QueryRowContext(ctx, "SELECT count(*) FROM messages WHERE account_id=?", account).Scan(&left); err != nil {
		t.Fatal(err)
	}
	if err := store.db.QueryRowContext(ctx, "SELECT count(*) FROM search WHERE search MATCH 'quokka'").Scan(&searchable); err != nil {
		t.Fatal(err)
	}
	if left != total-removalBatch || searchable != left {
		t.Fatalf("%d messages left, %d of them searchable; want %d of both", left, searchable, total-removalBatch)
	}
}
