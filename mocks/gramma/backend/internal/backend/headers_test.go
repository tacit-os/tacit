package backend

import (
	"strings"
	"testing"
)

func TestMIMEKeepsHeaderFieldsInOrderAndDecoded(t *testing.T) {
	wire := "Received: from relay.example.org\r\n by mx.example.net; Tue, 1 Dec 2026 09:00:00 +0000\r\n" +
		"From: =?UTF-8?Q?=C3=89lodie?= <elodie@example.org>\r\nTo: reader@example.org\r\n" +
		"Message-ID: <one@example.org>\r\nSubject: =?UTF-8?Q?Gr=C3=BC=C3=9Fe?=\r\n\r\nBody"
	m, err := ReadMIME(strings.NewReader(wire))
	if err != nil {
		t.Fatal(err)
	}
	want := []HeaderField{
		{"Received", "from relay.example.org by mx.example.net; Tue, 1 Dec 2026 09:00:00 +0000"},
		{"From", "Élodie <elodie@example.org>"},
		{"To", "reader@example.org"},
		{"Message-ID", "<one@example.org>"},
		{"Subject", "Grüße"},
	}
	if len(m.Headers) != len(want) {
		t.Fatalf("headers = %+v", m.Headers)
	}
	for i := range want {
		if m.Headers[i] != want[i] {
			t.Fatalf("field %d = %+v, want %+v", i, m.Headers[i], want[i])
		}
	}
}

func TestMIMEHeaderIsCutAfterItsLastWholeField(t *testing.T) {
	long := strings.Repeat("a", maxHeaderBytes/2)
	wire := "From: sender@example.org\r\nX-One: " + long + "\r\nX-Two: " + long + "\r\nX-Three: c\r\n\r\nBody"
	m, err := ReadMIME(strings.NewReader(wire))
	if err != nil {
		t.Fatal(err)
	}
	if len(m.Headers) != 2 || m.Headers[1].Name != "X-One" {
		t.Fatalf("kept %d fields", len(m.Headers))
	}
}

func TestHeadersAreKeptBesideTheMessage(t *testing.T) {
	s, _, _ := openTest(t)
	m := incoming("imap:headers")
	m.Headers = []HeaderField{{"From", "Élodie <elodie@example.org>"}, {"Reply-To", "desk@example.org"}}
	if _, err := s.CacheBatch(ctx, "work", Batch{Messages: []Message{m}}); err != nil {
		t.Fatal(err)
	}
	page, err := s.List(ctx, Query{AccountID: "work", Search: "Ärztliche"})
	if err != nil || len(page.Messages) != 1 {
		t.Fatalf("cached mail not found: %v", err)
	}
	id := page.Messages[0].ID
	fields, err := s.Headers(ctx, id)
	if err != nil || len(fields) != 2 || fields[1].Value != "desk@example.org" {
		t.Fatalf("headers = %+v, %v", fields, err)
	}
	// A flag change writes the message without its header; the header stays.
	unread := false
	if _, err := s.Patch(ctx, id, MessagePatch{Unread: &unread}); err != nil {
		t.Fatal(err)
	}
	if fields, _ = s.Headers(ctx, id); len(fields) != 2 {
		t.Fatalf("headers after a flag change = %+v", fields)
	}
	// A draft has no stored header: its main fields are rebuilt from the message.
	if fields, err = s.Headers(ctx, draft(t, s, "Notes").ID); err != nil || len(fields) < 3 ||
		fields[0] != (HeaderField{"From", "Lorenz <lorenz@tacit.example>"}) || fields[1] != (HeaderField{"To", "mara@example.com"}) {
		t.Fatalf("draft headers = %+v, %v", fields, err)
	}
	if _, err = s.Headers(ctx, "missing"); err != ErrNotFound {
		t.Fatalf("missing mail: %v", err)
	}
}
