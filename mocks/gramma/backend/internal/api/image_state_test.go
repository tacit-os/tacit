package api

import (
	"context"
	"crypto/sha256"
	"database/sql"
	"encoding/hex"
	"errors"
	"os"
	"path/filepath"
	"strings"
	"gramma.local/backend/internal/backend"
	"testing"
)

func TestImageStateUsesCurrentCacheAndEffectivePermission(t *testing.T) {
	path := filepath.Join(t.TempDir(), "mail.sqlite")
	store, err := backend.Open(path)
	if err != nil {
		t.Fatal(err)
	}
	defer store.Close()
	if err := store.Seed(context.Background()); err != nil {
		t.Fatal(err)
	}
	provider := &backend.MockProvider{Store: store}
	h := New(backend.NewService(store, provider), provider)
	const id = "seed-rich-text"
	message, err := store.Get(context.Background(), id)
	if err != nil {
		t.Fatal(err)
	}
	// Whether the remote-image route may ask the sender's server.
	allowed := func() bool {
		t.Helper()
		allowed, err := store.MessageImagesAllowed(context.Background(), id)
		if err != nil {
			t.Fatal(err)
		}
		return allowed
	}
	// The pictures already here, as the conversation brings them.
	cached := func() []backend.RemoteImage {
		t.Helper()
		route := "/v1/conversations/" + message.ConversationID + "?account_id=" + message.AccountID
		for _, m := range decode[[]backend.Message](t, request(t, h, "GET", route, nil, 200)) {
			if m.ID == id {
				return m.RemoteImages
			}
		}
		t.Fatal("message missing from its conversation")
		return nil
	}
	if _, err := store.MessageImagesAllowed(context.Background(), "unknown"); !errors.Is(err, backend.ErrNotFound) {
		t.Fatalf("unknown message: %v", err)
	}
	if allowed() || len(cached()) != 0 {
		t.Fatal("images allowed or cached from the start")
	}
	request(t, h, "PUT", "/v1/settings/image-policy", map[string]string{"policy": "always"}, 200)
	if !allowed() {
		t.Fatal("global permission missing")
	}
	request(t, h, "PUT", "/v1/messages/seed-rich-text/image-policy", map[string]string{"policy": "never"}, 200)
	if allowed() {
		t.Fatal("sender override ignored")
	}
	request(t, h, "POST", "/v1/messages/seed-rich-text/image-consent", map[string]any{}, 200)
	if !allowed() {
		t.Fatal("explicit message consent missing")
	}
	data := []byte("GIF89a-local-image")
	sum := sha256.Sum256(data)
	digest := hex.EncodeToString(sum[:])
	file := filepath.Join(path+".blobs", digest)
	if err := os.WriteFile(file, data, 0600); err != nil {
		t.Fatal(err)
	}
	db, err := sql.Open("sqlite", path)
	if err != nil {
		t.Fatal(err)
	}
	defer db.Close()
	const raw = "https://images.example.test/picture.gif"
	if _, err := db.Exec("INSERT INTO remote_images VALUES(?,?,?,?)", "seed-rich-text", raw, digest, "image/gif"); err != nil {
		t.Fatal(err)
	}
	v := cached()
	if len(v) != 1 || v[0].URL != raw || !strings.HasPrefix(v[0].Source, "gramma-image:") {
		t.Fatalf("cache state: %+v", v)
	}
	if err := os.Remove(file); err != nil {
		t.Fatal(err)
	}
	if len(cached()) != 0 {
		t.Fatal("stale image inventory survived removed file")
	}
}
