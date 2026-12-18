package backend

import (
	"testing"
	"time"
)

func TestRetainedMailVisibleOnlyWhileConnected(t *testing.T) {
	store, _, service := openTest(t)
	manager, account := disconnectFixture(t, store)
	message := Message{AccountID: account, RemoteID: "retained-1", ConversationID: "thread",
		Mailbox: "Inbox", From: Address{Email: "sender@example.test"}, Subject: "retained", Date: time.Now()}
	if _, err := store.CacheBatch(ctx, account, Batch{Messages: []Message{message}}); err != nil {
		t.Fatal(err)
	}
	draft := disconnectDraft(t, store, account, "retained draft")
	check := func(want int) {
		t.Helper()
		inbox, err := store.ListView(ctx, ViewQuery{Query: Query{AccountID: account, Mailbox: "Inbox"}})
		if err != nil || inbox.Total != want {
			t.Fatalf("inbox: %d, %v, want %d", inbox.Total, err, want)
		}
		search, err := store.ListView(ctx, ViewQuery{Query: Query{Search: "retained"}})
		if err != nil || search.Total != want {
			t.Fatalf("search: %d, %v, want %d", search.Total, err, want)
		}
		drafts, err := store.List(ctx, Query{AccountID: account, Mailbox: "Drafts"})
		if err != nil || drafts.Total != want {
			t.Fatalf("drafts: %d, %v, want %d", drafts.Total, err, want)
		}
		thread, err := store.Conversation(ctx, account, "thread")
		if err != nil || len(thread) != want {
			t.Fatalf("thread: %d, %v, want %d", len(thread), err, want)
		}
	}
	check(1)
	if err := service.DisconnectInternetAccount(ctx, manager, account, false); err != nil {
		t.Fatal(err)
	}
	check(0)
	if _, err := store.Get(ctx, draft.ID); err != nil {
		t.Fatalf("retained draft was lost: %v", err)
	}
	savedAccount, err := store.Account(ctx, account)
	if err != nil {
		t.Fatal(err)
	}
	savedAccount.Provider = ManagedIMAP
	if err := store.saveManagedAccount(ctx, savedAccount); err != nil {
		t.Fatal(err)
	}
	check(1)
}
