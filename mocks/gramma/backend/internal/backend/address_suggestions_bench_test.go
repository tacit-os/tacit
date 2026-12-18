package backend

import (
	"path/filepath"
	"testing"
)

func BenchmarkAddressSuggestionsLargeCache(b *testing.B) {
	store, err := Open(filepath.Join(b.TempDir(), "mail.sqlite"))
	if err != nil {
		b.Fatal(err)
	}
	defer store.Close()
	_, err = store.db.Exec(`
		INSERT INTO accounts VALUES('work','Work','me@example.test','mock');
		WITH RECURSIVE numbers(n) AS (VALUES(1) UNION ALL SELECT n+1 FROM numbers WHERE n<50000)
		INSERT INTO messages(id,account_id,remote_id,conversation_id,mailbox,date,payload,search_text)
		SELECT printf('message-%d',n),'work',NULL,'thread','Inbox','2026-01-01T00:00:00Z',
			json_object('from',json_object('name',printf('Contact %d',n%2000),'email',printf('person%d@example.test',n%2000)),
				'to',json_array(json_object('name','Me','email','me@example.test')),'body_text',hex(zeroblob(512))), ''
		FROM numbers;`)
	if err != nil {
		b.Fatal(err)
	}
	b.ResetTimer()
	for n := 0; n < b.N; n++ {
		rows, err := store.SuggestAddresses(ctx, "work", "person14")
		if err != nil || len(rows) != 8 {
			b.Fatalf("got %d suggestions, %v", len(rows), err)
		}
	}
}
