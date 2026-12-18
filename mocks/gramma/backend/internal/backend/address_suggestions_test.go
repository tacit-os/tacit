package backend

import (
	"reflect"
	"testing"
)

func TestSuggestAddressesUsesCachedCorrespondents(t *testing.T) {
	store, fixture := contractStore(t)
	message := fixture.Messages[0]
	message.From = Address{Name: "Anna Richter", Email: "Anna@work.test"}
	message.To = []Address{{Email: "a@query.test"}, {Name: "Anna", Email: "anna@work.test"}}
	message.Cc = []Address{{Name: "Annalena", Email: "cc@work.test"}}
	tx, err := store.db.BeginTx(ctx, nil)
	if err != nil {
		t.Fatal(err)
	}
	defer tx.Rollback()
	if err = store.write(ctx, tx, message); err != nil {
		t.Fatal(err)
	}
	if err = tx.Commit(); err != nil {
		t.Fatal(err)
	}
	want := []Address{{Name: "Anna", Email: "anna@work.test"}, {Name: "Annalena", Email: "cc@work.test"}}
	got, err := store.SuggestAddresses(ctx, message.AccountID, "  AnNa ")
	if err != nil || !reflect.DeepEqual(got, want) {
		t.Fatalf("suggestions = %#v, %v, want %#v", got, err, want)
	}
	got, err = store.SuggestAddresses(ctx, "query-b", "anna")
	if err != nil || len(got) != 0 {
		t.Fatalf("other account returned %#v, %v", got, err)
	}
	got, err = store.SuggestAddresses(ctx, message.AccountID, "a@query")
	if err != nil {
		t.Fatal(err)
	}
	for _, address := range got {
		if address.Email == "a@query.test" {
			t.Fatalf("own address returned in %#v", got)
		}
	}
}

func TestAddressProjectionFollowsMailboxChanges(t *testing.T) {
	store, _ := contractStore(t)
	check := func(want int) {
		t.Helper()
		addresses, err := store.SuggestAddresses(ctx, "query-a", "zed@query.test")
		if err != nil || len(addresses) != want {
			t.Fatalf("suggestions = %#v, %v, want %d", addresses, err, want)
		}
	}
	check(1)
	for _, folder := range []string{"Trash", "Inbox"} {
		if _, err := store.db.Exec("UPDATE messages SET mailbox=? WHERE id='query-a-old'", folder); err != nil {
			t.Fatal(err)
		}
		if folder == "Trash" {
			check(0)
		} else {
			check(1)
		}
	}
	if _, err := store.db.Exec("DELETE FROM messages WHERE id='query-a-old'"); err != nil {
		t.Fatal(err)
	}
	check(0)
}
