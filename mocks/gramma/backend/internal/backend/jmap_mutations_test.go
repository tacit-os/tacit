package backend

import (
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"path/filepath"
	"reflect"
	"testing"
	"time"
)

func TestJMAPMailboxMutationsReachServerAndSyncBack(t *testing.T) {
	var requests []map[string]any
	var reject bool
	var server *httptest.Server
	server = httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.URL.Path == "/session" {
			_ = json.NewEncoder(w).Encode(map[string]any{
				"capabilities":    map[string]any{"urn:ietf:params:jmap:core": struct{}{}, "urn:ietf:params:jmap:mail": struct{}{}},
				"primaryAccounts": map[string]string{"urn:ietf:params:jmap:mail": "account"},
				"apiUrl":          server.URL + "/api",
			})
			return
		}
		var request struct {
			Calls [][]json.RawMessage `json:"methodCalls"`
		}
		if err := json.NewDecoder(r.Body).Decode(&request); err != nil || len(request.Calls) != 1 || len(request.Calls[0]) != 3 {
			t.Error("invalid JMAP request")
			w.WriteHeader(http.StatusBadRequest)
			return
		}
		call := request.Calls[0]
		var name string
		_ = json.Unmarshal(call[0], &name)
		var response string
		switch name {
		case "Mailbox/get":
			response = `{"list":[{"id":"in","role":"inbox"},{"id":"trash","role":"trash"}]}`
		case "Email/set":
			var params struct {
				Update map[string]map[string]any `json:"update"`
			}
			_ = json.Unmarshal(call[1], &params)
			requests = append(requests, params.Update["one"])
			response = `{"updated":{"one":null}}`
			if reject {
				response = `{"notUpdated":{"one":{"type":"forbidden"}}}`
			}
		default:
			t.Errorf("unexpected JMAP method %q", name)
			w.WriteHeader(http.StatusBadRequest)
			return
		}
		_ = json.NewEncoder(w).Encode(map[string]any{"methodResponses": [][]any{{name, json.RawMessage(response), call[2]}}})
	}))
	defer server.Close()

	ctx := context.Background()
	store, err := Open(filepath.Join(t.TempDir(), "test.sqlite"))
	if err != nil {
		t.Fatal(err)
	}
	defer store.Close()
	managed := NewManagedAccounts(store, nil)
	managed.jmapEndpoint = server.URL + "/session"
	account := Account{ID: "managed-jmap-owner", Email: "owner@example.test", Provider: ManagedJMAP}
	managed.cacheFastmailToken(account.ID, GoogleTokens{AccessToken: "fixture", ExpiresIn: 3600})
	NewService(store, AccountProviders{ManagedJMAP: managed})
	if err := store.saveManagedAccount(ctx, account); err != nil {
		t.Fatal(err)
	}

	inbound := Message{RemoteID: "jmap:one", ConversationID: "thread", Mailbox: "Inbox", Unread: true,
		From: Address{Email: "sender@example.test"}, Subject: "JMAP change", Date: time.Now()}
	cache := func() Message {
		t.Helper()
		if _, err := store.CacheBatch(ctx, account.ID, Batch{Messages: []Message{inbound}}); err != nil {
			t.Fatal(err)
		}
		rows, err := store.Conversation(ctx, account.ID, inbound.ConversationID)
		if err != nil || len(rows) != 1 {
			t.Fatalf("expected one conversation message: %+v %v", rows, err)
		}
		return rows[0]
	}
	msg := cache()
	read, flagged := false, true
	if _, err := store.Patch(ctx, msg.ID, MessagePatch{Unread: &read, Flagged: &flagged}); err != nil {
		t.Fatal(err)
	}
	token, err := store.TrashConversation(ctx, account.ID, inbound.ConversationID)
	if err != nil {
		t.Fatal(err)
	}
	if err := store.UndoConversationTrash(ctx, token); err != nil {
		t.Fatal(err)
	}
	reject = true
	if _, err := store.Patch(ctx, msg.ID, MessagePatch{Mailbox: "Trash"}); err == nil {
		t.Fatal("must surface a rejected server mutation")
	}
	cached, err := store.Get(ctx, msg.ID)
	if err != nil || cached.Mailbox != "Inbox" || cached.Unread || !cached.Flagged {
		t.Fatalf("rejected update changed cached message: %+v %v", cached, err)
	}
	want := []map[string]any{
		{"keywords/$seen": true, "keywords/$flagged": true},
		{"mailboxIds": map[string]any{"trash": true}},
		{"mailboxIds": map[string]any{"in": true}},
		{"mailboxIds": map[string]any{"trash": true}},
	}
	if !reflect.DeepEqual(requests, want) {
		t.Fatalf("patches = %#v", requests)
	}
	inbound.Mailbox = "Archive"
	updated := cache()
	if updated.ID != msg.ID || updated.Mailbox != "Archive" || !updated.Unread || updated.Flagged {
		t.Fatalf("server state did not replace local state: %+v", updated)
	}
}

func TestJMAPImportReleasesRecentMailBeforeArchive(t *testing.T) {
	var filters []map[string]string
	var server *httptest.Server
	server = httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.URL.Path == "/session" {
			_ = json.NewEncoder(w).Encode(map[string]any{
				"capabilities":    map[string]any{"urn:ietf:params:jmap:core": struct{}{}, "urn:ietf:params:jmap:mail": struct{}{}},
				"primaryAccounts": map[string]string{"urn:ietf:params:jmap:mail": "account"},
				"apiUrl":          server.URL + "/api",
			})
			return
		}
		var request struct {
			Calls [][]json.RawMessage `json:"methodCalls"`
		}
		if err := json.NewDecoder(r.Body).Decode(&request); err != nil || len(request.Calls) != 1 || len(request.Calls[0]) != 3 {
			t.Error("invalid JMAP request")
			w.WriteHeader(http.StatusBadRequest)
			return
		}
		call := request.Calls[0]
		var name string
		_ = json.Unmarshal(call[0], &name)
		response := `{"state":"initial","list":[]}`
		if name == "Email/query" {
			var args struct {
				Filter map[string]string `json:"filter"`
			}
			_ = json.Unmarshal(call[1], &args)
			filters = append(filters, args.Filter)
			response = `{"queryState":"empty","ids":[],"total":0}`
		}
		_ = json.NewEncoder(w).Encode(map[string]any{"methodResponses": [][]any{{name, json.RawMessage(response), call[2]}}})
	}))
	defer server.Close()

	ctx := context.Background()
	store, err := Open(filepath.Join(t.TempDir(), "test.sqlite"))
	if err != nil {
		t.Fatal(err)
	}
	defer store.Close()
	account := Account{ID: "managed-jmap-owner", Email: "owner@example.test", Provider: ManagedJMAP, ImportPending: true}
	managed := NewManagedAccounts(store, nil)
	managed.jmapEndpoint = server.URL + "/session"
	managed.cacheFastmailToken(account.ID, GoogleTokens{AccessToken: "fixture", ExpiresIn: 3600})
	service := NewService(store, AccountProviders{ManagedJMAP: managed})
	if err := store.saveManagedAccount(ctx, account); err != nil {
		t.Fatal(err)
	}
	var released bool
	progress := func(saved, _ int) { released = released || saved == -2 }
	recent, err := service.SyncWithProgress(ctx, account.ID, progress)
	if err != nil || !recent.HasMore || !released {
		t.Fatalf("recent import did not release the mailbox: %+v %v", recent, err)
	}
	stored, err := store.Account(ctx, account.ID)
	if err != nil || !stored.ImportPending || !stored.RecentImportReady {
		t.Fatalf("recent import checkpoint missing: %+v %v", stored, err)
	}
	archive, err := service.SyncWithProgress(ctx, account.ID, progress)
	if err != nil || archive.HasMore {
		t.Fatalf("archive import did not finish: %+v %v", archive, err)
	}
	stored, err = store.Account(ctx, account.ID)
	if err != nil || stored.ImportPending || len(filters) != 2 || filters[0]["after"] == "" || filters[1]["before"] == "" {
		t.Fatalf("invalid final import state: %+v %v, filters: %+v", stored, err, filters)
	}
}
