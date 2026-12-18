package backend

import (
	"errors"
	"fmt"
	"testing"
	"time"
)

func TestMixedInboxSnapshotRecoversFromPaginationConflict(t *testing.T) {
	store, _, _ := openTest(t)
	start := time.Date(2022, 1, 1, 0, 0, 0, 0, time.UTC)
	var batch Batch
	for i := range 105 {
		id := fmt.Sprintf("snapshot-%03d", i)
		batch.Messages = append(batch.Messages, Message{RemoteID: id, ConversationID: id,
			From: Address{Email: "sender@example.test"}, Mailbox: "Inbox", Subject: id,
			Date: start.Add(time.Duration(i) * time.Minute)})
	}
	if _, err := store.CacheBatch(ctx, "work", batch); err != nil {
		t.Fatal(err)
	}
	query := ViewQuery{Query: Query{Mailbox: "Inbox", Limit: 100}}
	first, err := store.ListView(ctx, query)
	if err != nil || len(first.Messages) != 100 || first.Total <= 100 {
		t.Fatalf("expected a paginated inbox, got %d of %d: %v", len(first.Messages), first.Total, err)
	}

	message := Message{RemoteID: "snapshot-other-account", ConversationID: "snapshot-other-account",
		From: Address{Email: "sender@example.test"}, Mailbox: "Inbox", Subject: "Another account", Date: start}
	if _, err := store.CacheBatch(ctx, "personal", Batch{Messages: []Message{message}}); err != nil {
		t.Fatal(err)
	}
	stale := query
	stale.Offset, stale.Generation = 100, first.Generation
	if _, err := store.ListView(ctx, stale); !errors.Is(err, ErrConflict) {
		t.Fatalf("expected conflict for stale pagination: %v", err)
	}

	query.Snapshot = true
	snapshot, err := store.ListView(ctx, query)
	if err != nil || len(snapshot.Messages) != first.Total+1 || len(snapshot.Messages) != snapshot.Total {
		t.Fatalf("expected complete mixed inbox, got %d of %d: %v", len(snapshot.Messages), snapshot.Total, err)
	}
	var other, imported bool
	for _, row := range snapshot.Messages {
		other = other || (row.AccountID == "personal" && row.RemoteID == message.RemoteID)
		imported = imported || (row.AccountID == "work" && row.RemoteID == batch.Messages[0].RemoteID)
	}
	if !other || !imported {
		t.Fatal("snapshot omitted messages from either account")
	}
}
