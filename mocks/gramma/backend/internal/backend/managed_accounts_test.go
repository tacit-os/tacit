package backend

import (
	"context"
	"errors"
	"path/filepath"
	"testing"
)

type setupSecrets struct {
	items map[string][]byte
}

func (s setupSecrets) Get(_ context.Context, id string) ([]byte, error) {
	return s.items[id], nil
}

func (s setupSecrets) Put(_ context.Context, id string, value []byte) error {
	s.items[id] = value
	return nil
}

func (s setupSecrets) Delete(_ context.Context, id string) error {
	delete(s.items, id)
	return nil
}

func TestManagedSetupRejectsInvalidSettingsBeforeSaving(t *testing.T) {
	store, err := Open(filepath.Join(t.TempDir(), "mail.sqlite"))
	if err != nil {
		t.Fatal(err)
	}
	defer store.Close()
	secrets := setupSecrets{items: make(map[string][]byte)}
	manager := NewManagedAccounts(store, secrets)
	ctx := context.Background()
	base := InternetAccountSettings{
		Email: "user@example.test", IMAP: "imap.example.test:993", SMTP: "smtp.example.test:465", Password: "fixture",
	}
	for _, edit := range []func(*InternetAccountSettings){
		func(s *InternetAccountSettings) { s.Email = "Name <user@example.test>" },
		func(s *InternetAccountSettings) { s.IMAP = "https://imap.example.test:993" },
		func(s *InternetAccountSettings) { s.SMTP = "smtp.example.test:65536" },
		func(s *InternetAccountSettings) { s.Password = "" },
	} {
		input := base
		edit(&input)
		if _, err := manager.Connect(ctx, input); !errors.Is(err, ErrInvalid) {
			t.Fatalf("Connect returned %v, want invalid input", err)
		}
	}
	accounts, err := store.Accounts(ctx)
	if err != nil || len(accounts) != 0 || len(secrets.items) != 0 {
		t.Fatalf("rejected setup persisted an account or secret: accounts=%d secrets=%d err=%v", len(accounts), len(secrets.items), err)
	}
}

// Google can name a mailbox differently than when it was added; signing in again must reach the same account
// rather than add the mailbox a second time.
func TestGmailMailboxIsFoundHoweverItIsSpelled(t *testing.T) {
	store, _, _ := openTest(t)
	if err := store.saveManagedAccount(ctx, Account{ID: "managed-imap-first.last@googlemail.com",
		Name: "first.last@googlemail.com", Email: "first.last@googlemail.com", Provider: ManagedIMAP}); err != nil {
		t.Fatal(err)
	}
	for _, email := range []string{"first.last@gmail.com", "FirstLast@googlemail.com", "firstlast@gmail.com"} {
		found, err := store.gmailAccount(ctx, email)
		if err != nil || found.ID != "managed-imap-first.last@googlemail.com" {
			t.Fatalf("%s found %q, %v", email, found.ID, err)
		}
	}
	// Still being cleared away, it is found, so signing in again brings back what is left of it.
	if _, err := store.db.ExecContext(ctx, "UPDATE accounts SET provider=? WHERE id=?", removingIMAP,
		"managed-imap-first.last@googlemail.com"); err != nil {
		t.Fatal(err)
	}
	if found, err := store.gmailAccount(ctx, "first.last@gmail.com"); err != nil || found.ID != "managed-imap-first.last@googlemail.com" {
		t.Fatalf("the account being removed was not found: %q, %v", found.ID, err)
	}
	for _, email := range []string{"first.last@example.com", "other@gmail.com", "first.last@gmail.co"} {
		if found, err := store.gmailAccount(ctx, email); err != nil || found.ID != "" {
			t.Fatalf("%s found %q, %v", email, found.ID, err)
		}
	}
}
