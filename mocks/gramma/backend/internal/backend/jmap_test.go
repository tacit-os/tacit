package backend

import (
	"context"
	"encoding/json"
	"io"
	"net/http"
	"net/http/httptest"
	"path/filepath"
	"strings"
	"testing"
)

func TestJMAPReceiveAndSubmit(t *testing.T) {
	var server *httptest.Server
	server = httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Header.Get("Authorization") != "Bearer fixture-token" {
			t.Error("missing bearer authorization")
			w.WriteHeader(http.StatusUnauthorized)
			return
		}
		w.Header().Set("Content-Type", "application/json")
		switch r.URL.Path {
		case "/session":
			_ = json.NewEncoder(w).Encode(map[string]any{
				"capabilities": map[string]any{
					"urn:ietf:params:jmap:core":       map[string]any{},
					"urn:ietf:params:jmap:mail":       map[string]any{},
					"urn:ietf:params:jmap:submission": map[string]any{},
				},
				"primaryAccounts": map[string]string{"urn:ietf:params:jmap:mail": "account"},
				"apiUrl":          server.URL + "/api",
				"downloadUrl":     server.URL + "/download/{accountId}/{blobId}/{name}?type={type}",
				"uploadUrl":       server.URL + "/upload/{accountId}",
			})
		case "/download/account/blob/download":
			_, _ = io.WriteString(w, "From: Sender <sender@example.test>\r\nTo: owner@example.test\r\nSubject: JMAP test\r\n\r\nHello.")
		case "/upload/account":
			body, _ := io.ReadAll(r.Body)
			if r.Header.Get("Content-Type") != "message/rfc822" || !strings.Contains(string(body), "Subject: Test submission") {
				t.Errorf("unexpected message upload")
			}
			w.WriteHeader(http.StatusCreated)
			_, _ = io.WriteString(w, `{"blobId":"out-blob"}`)
		case "/api":
			jmapFixtureMethod(t, w, r)
		default:
			// The library supplies a name in a URI template and may choose a
			// different filename for the same blob.
			if strings.HasPrefix(r.URL.Path, "/download/account/blob/") {
				_, _ = io.WriteString(w, "From: sender@example.test\r\nSubject: JMAP test\r\n\r\nHello.")
				return
			}
			http.NotFound(w, r)
		}
	}))
	defer server.Close()
	ctx := context.Background()
	box, err := openJMAP(ctx, server.URL+"/session", "fixture-token")
	if err != nil {
		t.Fatal(err)
	}
	page, err := box.receive(ctx, "0")
	if err != nil || len(page.Messages) != 1 {
		t.Fatalf("receive result %+v, %v", page, err)
	}
	m := page.Messages[0]
	if m.RemoteID != "jmap:remote" || m.Mailbox != "Inbox" || !m.Unread || !m.Flagged || m.Subject != "JMAP test" {
		t.Errorf("unexpected imported message %+v", m)
	}
	delta, err := box.receive(ctx, `{"State":"initial","Imported":true}`)
	if err != nil || len(delta.Removed) != 1 || delta.Removed[0] != "jmap:remote" || delta.HasMore {
		t.Fatalf("unexpected changes %+v, %v", delta, err)
	}
	store, err := Open(filepath.Join(t.TempDir(), "test.sqlite"))
	if err != nil {
		t.Fatal(err)
	}
	defer store.Close()
	address := "owner@example.test"
	sent, err := box.send(ctx, store, Account{Email: address}, Message{
		From: Address{Email: address}, To: []Address{{Email: "to@example.test"}},
		Bcc: []Address{{Email: "blind@example.test"}}, Subject: "Test submission", BodyText: "Sent through JMAP",
	})
	if err != nil || sent.RemoteID != "jmap:out-email" || sent.SentAt.IsZero() {
		t.Fatalf("unexpected receipt %+v, %v", sent, err)
	}
}

func jmapFixtureMethod(t *testing.T, w http.ResponseWriter, r *http.Request) {
	t.Helper()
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
		response = `{"list":[{"id":"in","role":"inbox"},{"id":"drafts","role":"drafts"},{"id":"sent","role":"sent"}]}`
	case "Email/get":
		if strings.Contains(string(call[1]), "unavailable") {
			response = `{"state":"initial","list":[]}`
		} else {
			response = `{"state":"initial","list":[{"id":"remote","blobId":"blob","mailboxIds":{"in":true},"keywords":{"$flagged":true}}]}`
		}
	case "Email/query":
		response = `{"queryState":"query","position":0,"ids":["remote"]}`
	case "Email/changes":
		response = `{"oldState":"initial","newState":"next","destroyed":["remote"]}`
	case "Identity/get":
		response = `{"list":[{"id":"id","email":"owner@example.test"}]}`
	case "Email/import":
		if !strings.Contains(string(call[1]), "out-blob") {
			t.Error("import did not use the uploaded message")
		}
		response = `{"created":{"draft":{"id":"out-email"}}}`
	case "EmailSubmission/set":
		for _, want := range []string{"blind@example.test", "out-email", "#send", "mailboxIds"} {
			if !strings.Contains(string(call[1]), want) {
				t.Errorf("JMAP submission missing %s", want)
			}
		}
		response = `{"created":{"send":{"id":"submitted"}}}`
	default:
		t.Errorf("unexpected JMAP method %q", name)
		w.WriteHeader(http.StatusBadRequest)
		return
	}
	_ = json.NewEncoder(w).Encode(map[string]any{
		"methodResponses": [][]any{{name, json.RawMessage(response), call[2]}},
	})
}
