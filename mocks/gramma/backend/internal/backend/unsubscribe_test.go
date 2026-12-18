package backend

import (
	"io"
	"net/http"
	"strings"
	"testing"
)

func readListMail(t *testing.T, headers string) Message {
	t.Helper()
	m, err := ReadMIME(strings.NewReader("From: Studio Newsletter <news@studio.example>\r\nTo: reader@example.org\r\n" +
		"Subject: Reading list\r\n" + headers + "\r\nBody"))
	if err != nil {
		t.Fatal(err)
	}
	return m
}

func TestListUnsubscribeIsRead(t *testing.T) {
	m := readListMail(t, "List-Id: Studio news <news.studio.example>\r\n"+
		"List-Unsubscribe: <mailto:leave@studio.example?subject=stop>, <https://studio.example/u/1>\r\n"+
		"List-Unsubscribe-Post: List-Unsubscribe=One-Click\r\n")
	want := Unsubscribe{List: "news.studio.example", URL: "https://studio.example/u/1", Mail: "mailto:leave@studio.example?subject=stop", OneClick: true}
	if m.Unsubscribe == nil || *m.Unsubscribe != want {
		t.Fatalf("unsubscribe = %+v", m.Unsubscribe)
	}
	if m = readListMail(t, "List-Unsubscribe: <http://studio.example/u/1>\r\nList-Unsubscribe-Post: List-Unsubscribe=One-Click\r\n"); m.Unsubscribe != nil {
		t.Fatalf("plain HTTP was kept: %+v", m.Unsubscribe)
	}
	m = readListMail(t, "List-Unsubscribe: <https://studio.example/u/1>\r\n")
	if m.Unsubscribe == nil || m.Unsubscribe.OneClick || m.Unsubscribe.List != "news@studio.example" {
		t.Fatalf("a page without one-click, named by its sender: %+v", m.Unsubscribe)
	}
	if m = readListMail(t, ""); m.Unsubscribe != nil {
		t.Fatal("mail without a list offers unsubscribe")
	}
}

func cacheListMail(t *testing.T, s *Store, remote string, u *Unsubscribe) Message {
	t.Helper()
	m := incoming(remote)
	m.ConversationID = remote
	m.Unsubscribe = u
	if _, err := s.CacheBatch(ctx, "work", Batch{Messages: []Message{m}}); err != nil {
		t.Fatal(err)
	}
	thread, err := s.Conversation(ctx, "work", remote)
	if err != nil || len(thread) != 1 {
		t.Fatalf("cached list mail: %v", err)
	}
	return thread[0]
}

func TestOneClickUnsubscribePostsAndIsRemembered(t *testing.T) {
	s, _, svc := openTest(t)
	var posted []string
	s.remoteImagesHTTP = &http.Client{Transport: gmailTestTransport(func(r *http.Request) (*http.Response, error) {
		body, _ := io.ReadAll(r.Body)
		posted = append(posted, r.Method+" "+r.URL.String()+" "+string(body)+" "+r.Header.Get("Content-Type"))
		return gmailTestResponse(http.StatusOK, ""), nil
	})}
	m := cacheListMail(t, s, "imap:list-one", &Unsubscribe{List: "news.studio.example", URL: "https://studio.example/u/1", OneClick: true})
	result, err := svc.Unsubscribe(ctx, m.ID)
	if err != nil || !result.Done || result.Open != "" {
		t.Fatalf("result = %+v, %v", result, err)
	}
	if len(posted) != 1 || posted[0] != "POST https://studio.example/u/1 List-Unsubscribe=One-Click application/x-www-form-urlencoded" {
		t.Fatalf("posted = %q", posted)
	}
	// Later mail from the same list is marked as left.
	later := cacheListMail(t, s, "imap:list-two", &Unsubscribe{List: "news.studio.example", URL: "https://studio.example/u/2", OneClick: true})
	if err := s.MarkUnsubscribed(ctx, &later); err != nil || !later.Unsubscribed {
		t.Fatalf("later mail not marked: %v", err)
	}
}

func TestRefusedOneClickIsNotRemembered(t *testing.T) {
	s, _, svc := openTest(t)
	s.remoteImagesHTTP = &http.Client{Transport: gmailTestTransport(func(*http.Request) (*http.Response, error) {
		return gmailTestResponse(http.StatusInternalServerError, ""), nil
	})}
	m := cacheListMail(t, s, "imap:list-refused", &Unsubscribe{List: "news.studio.example", URL: "https://studio.example/u/1", OneClick: true})
	if _, err := svc.Unsubscribe(ctx, m.ID); err == nil {
		t.Fatal("a refused unsubscribe succeeded")
	}
	if err := s.MarkUnsubscribed(ctx, &m); err != nil || m.Unsubscribed {
		t.Fatalf("a refused unsubscribe was remembered: %v", err)
	}
}

func TestUnsubscribeByMailQueuesAMail(t *testing.T) {
	s, _, svc := openTest(t)
	m := cacheListMail(t, s, "imap:list-mail", &Unsubscribe{List: "news.studio.example", Mail: "mailto:leave@studio.example?subject=stop%20please"})
	result, err := svc.Unsubscribe(ctx, m.ID)
	if err != nil || !result.Done {
		t.Fatalf("result = %+v, %v", result, err)
	}
	jobs, err := s.ActiveJobs(ctx)
	if err != nil || len(jobs) != 1 {
		t.Fatalf("jobs = %+v, %v", jobs, err)
	}
	sent, _ := s.Get(ctx, jobs[0].MessageID)
	if sent.To[0].Email != "leave@studio.example" || sent.Subject != "stop please" || sent.BodyText != "unsubscribe" {
		t.Fatalf("unsubscribe mail = %+v", sent)
	}
}

func TestUnsubscribeWithOnlyAPageReturnsIt(t *testing.T) {
	s, _, svc := openTest(t)
	m := cacheListMail(t, s, "imap:list-page", &Unsubscribe{List: "news.studio.example", URL: "https://studio.example/u/1"})
	result, err := svc.Unsubscribe(ctx, m.ID)
	if err != nil || result.Done || result.Open != "https://studio.example/u/1" {
		t.Fatalf("result = %+v, %v", result, err)
	}
	if err := s.MarkUnsubscribed(ctx, &m); err != nil || m.Unsubscribed {
		t.Fatalf("a page not yet visited was remembered as left: %v", err)
	}
	plain := cacheListMail(t, s, "imap:no-list", nil)
	if _, err := svc.Unsubscribe(ctx, plain.ID); err != ErrInvalid {
		t.Fatalf("mail without a list: %v", err)
	}
}
