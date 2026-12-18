package backend

import (
	"strings"
	"testing"
)

func TestCacheWithAnotherLayoutIsRefused(t *testing.T) {
	s, _, _ := openTest(t)
	var version int
	if err := s.db.QueryRow("PRAGMA user_version").Scan(&version); err != nil || version != schemaVersion {
		t.Fatalf("new cache has layout %d, %v", version, err)
	}
	path := s.path
	if _, err := s.db.Exec("PRAGMA user_version=4"); err != nil {
		t.Fatal(err)
	}
	s.Close()
	if reopened, err := Open(path); err == nil {
		reopened.Close()
		t.Fatal("an older cache was opened")
	} else if !strings.Contains(err.Error(), "delete it") {
		t.Fatalf("the error does not say what to do: %v", err)
	}
}

func TestCacheWithTheBaseLayoutIsMigrated(t *testing.T) {
	s, _, _ := openTest(t)
	path := s.path
	if _, err := s.db.Exec("DROP TABLE message_headers; PRAGMA user_version=6"); err != nil {
		t.Fatal(err)
	}
	s.Close()
	reopened, err := Open(path)
	if err != nil {
		t.Fatal(err)
	}
	defer reopened.Close()
	var version, tables int
	if err := reopened.db.QueryRow("PRAGMA user_version").Scan(&version); err != nil || version != schemaVersion {
		t.Fatalf("migrated cache has layout %d, %v", version, err)
	}
	if err := reopened.db.QueryRow("SELECT count(*) FROM sqlite_master WHERE name='message_headers'").Scan(&tables); err != nil || tables != 1 {
		t.Fatalf("message_headers missing: %d, %v", tables, err)
	}
	if err := reopened.db.QueryRow("SELECT count(*) FROM sqlite_master WHERE name IN ('snoozes','woken')").Scan(&tables); err != nil || tables != 0 {
		t.Fatalf("Later's tables are left: %d, %v", tables, err)
	}
	if page, err := reopened.List(ctx, Query{Limit: 1}); err != nil || page.Total == 0 {
		t.Fatalf("mail lost in the migration: %v", err)
	}
}
