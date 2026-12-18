package backend

import (
	"strings"
	"testing"
)

// Saving a message finds its old search entry by its number, without reading the whole index, so imports never
// hold up the mailbox. Saved again it keeps one entry; taken away it leaves none.
func TestSearchEntryIsFoundWithoutReadingTheIndex(t *testing.T) {
	store, _, _ := openTest(t)
	var plan []string
	rows, err := store.db.QueryContext(ctx, "EXPLAIN QUERY PLAN DELETE FROM search WHERE rowid=(SELECT search_row FROM message_search_rows WHERE message_id=?)", "x")
	if err != nil {
		t.Fatal(err)
	}
	for rows.Next() {
		var id, parent, unused int
		var detail string
		if err := rows.Scan(&id, &parent, &unused, &detail); err != nil {
			t.Fatal(err)
		}
		plan = append(plan, detail)
	}
	rows.Close()
	if !strings.Contains(strings.Join(plan, "\n"), "VIRTUAL TABLE INDEX 0:=") {
		t.Fatalf("the search entry is not looked up by its number: %q", plan)
	}

	draft, err := store.SaveDraft(ctx, Message{AccountID: "work", Subject: "Wombat", BodyText: "first",
		To: []Address{{Email: "recipient@example.test"}}})
	if err != nil {
		t.Fatal(err)
	}
	draft.BodyText = "second"
	if draft, err = store.SaveDraft(ctx, draft); err != nil {
		t.Fatal(err)
	}
	count := func(query string) int {
		var n int
		if err := store.db.QueryRowContext(ctx, "SELECT count(*) FROM search WHERE search MATCH ?", query).Scan(&n); err != nil {
			t.Fatal(err)
		}
		return n
	}
	if count("wombat") != 1 || count("first") != 0 || count("second") != 1 {
		t.Fatalf("saved again, the draft has %d entries", count("wombat"))
	}
	if _, err := store.db.ExecContext(ctx, "DELETE FROM messages WHERE id=?", draft.ID); err != nil {
		t.Fatal(err)
	}
	var mapped int
	if err := store.db.QueryRowContext(ctx, "SELECT count(*) FROM message_search_rows WHERE message_id=?", draft.ID).Scan(&mapped); err != nil {
		t.Fatal(err)
	}
	if count("wombat") != 0 || mapped != 0 {
		t.Fatalf("a removed draft is still found: %d entries, %d numbers", count("wombat"), mapped)
	}
}
