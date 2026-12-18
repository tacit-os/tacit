package backend

import (
	"bytes"
	"encoding/base64"
	"strings"
	"testing"
	"time"
)

func TestGmailSentForwardStaysInOriginThread(t *testing.T) {
	store, _, _ := openTest(t)
	const origin = "gmail:origin"
	draft, err := store.SaveDraft(ctx, Message{
		AccountID: "work", ConversationID: origin,
		To: []Address{{Email: "recipient@example.test"}}, Subject: "Fwd: Review",
		BodyText: "OK\n\n---------- Forwarded message ----------\nFrom: sender@example.test\nSubject: Review\n\nOriginal",
	})
	if err != nil {
		t.Fatal(err)
	}
	if _, err := store.Queue(ctx, draft.ID, "forward"); err != nil {
		t.Fatal(err)
	}
	job, err := store.Claim(ctx)
	if err != nil {
		t.Fatal(err)
	}
	var wire bytes.Buffer
	if err := WriteMIME(&wire, job.Message, nil); err != nil {
		t.Fatal(err)
	}
	if err := store.finish(ctx, job, Receipt{RemoteID: "smtp:submission", SentAt: time.Now()}, nil); err != nil {
		t.Fatal(err)
	}
	check := func(remote string) {
		t.Helper()
		got, err := store.Get(ctx, draft.ID)
		if err != nil || got.ConversationID != origin || got.RemoteID != remote || got.Mailbox != "Sent" {
			t.Fatalf("forward left its local thread: %+v, %v", got, err)
		}
		if !strings.Contains(got.BodyHTML, `<blockquote type="cite">`) ||
			got.BodyParts == nil || len(got.BodyParts.HTML) < 2 {
			t.Fatal("the Sent copy lost its quoted history")
		}
	}
	check("smtp:submission")

	record := gmailMessage{
		ID: "forward", ThreadID: "provider-thread", LabelIDs: []string{"SENT"},
		Raw: base64.RawURLEncoding.EncodeToString(wire.Bytes()),
	}
	known := make(map[string]string)
	for _, body := range []bool{true, false} {
		item := gmailFetch{id: record.ID, body: body, record: record}
		if err := store.saveGmailFetch(ctx, "work", item, known, false, &SyncResult{}); err != nil {
			t.Fatal(err)
		}
		check("gmail:forward")
	}
}
