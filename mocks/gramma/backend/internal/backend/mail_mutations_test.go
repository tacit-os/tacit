package backend

import (
	"context"
	"path/filepath"
	"testing"
)

type spamTestAdapter struct {
	Provider
	destinations []string
}

func (a *spamTestAdapter) OwnsRemoteMessage(_ Account, id string) bool {
	return id == "opaque-id"
}

func (a *spamTestAdapter) PatchRemote(_ context.Context, _ Account, _ []Message, patch MessagePatch, _ map[string]string) error {
	a.destinations = append(a.destinations, patch.Mailbox)
	return nil
}

func TestMailActionsRouteSpamAndRestoreThroughAccountAdapter(t *testing.T) {
	ctx := context.Background()
	store, err := Open(filepath.Join(t.TempDir(), "mail.sqlite"))
	if err != nil {
		t.Fatal(err)
	}
	defer store.Close()
	adapter := &spamTestAdapter{}
	const provider = "test-adapter"
	NewService(store, AccountProviders{provider: adapter})
	account := Account{ID: "test", Email: "owner@example.test", Name: "Test", Provider: provider}
	if err := store.saveManagedAccount(ctx, account); err != nil {
		t.Fatal(err)
	}
	message := Message{RemoteID: "opaque-id", ConversationID: "thread", Mailbox: "Inbox",
		From: Address{Email: "sender@example.test"}, Subject: "Report spam"}
	if _, err := store.CacheBatch(ctx, account.ID, Batch{Messages: []Message{message}}); err != nil {
		t.Fatal(err)
	}
	thread, err := store.Conversation(ctx, account.ID, message.ConversationID)
	if err != nil || len(thread) != 1 {
		t.Fatalf("load conversation: %v", err)
	}
	for _, folder := range []string{"Spam", "Inbox"} {
		updated, err := store.Patch(ctx, thread[0].ID, MessagePatch{Mailbox: folder})
		if err != nil || updated.Mailbox != folder {
			t.Fatalf("move to %s: %s, %v", folder, updated.Mailbox, err)
		}
	}
	if len(adapter.destinations) != 2 || adapter.destinations[0] != "Spam" || adapter.destinations[1] != "Inbox" {
		t.Fatalf("adapter destinations = %v", adapter.destinations)
	}
}
