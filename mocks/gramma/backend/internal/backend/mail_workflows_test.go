package backend

import (
	"bytes"
	"fmt"
	"io"
	"net/mail"
	"slices"
	"strings"
	"testing"
	"time"
)

func TestFindOldArchivedAttachmentByFilename(t *testing.T) {
	store, _, _ := openTest(t)
	const filename = "Nebenkostenabrechnung 2018.pdf"
	content := []byte("%PDF-1.4 archived invoice")
	sender := Address{Email: "billing@example.test"}
	date := time.Date(2018, 6, 1, 10, 0, 0, 0, time.UTC)
	if _, err := store.CacheBatch(ctx, "work", Batch{Cursor: "archive", Messages: []Message{
		{RemoteID: "old-invoice", From: sender, Mailbox: "Archive", Date: date,
			Subject: "Your documents", Attachments: []Attachment{{Filename: filename, MediaType: "application/pdf", Data: content}}},
		{RemoteID: "new-mention", From: sender, Mailbox: "Inbox", Date: date.AddDate(8, 0, 0),
			Subject: "Question about the Nebenkostenabrechnung 2018"},
	}}); err != nil {
		t.Fatal(err)
	}

	page, err := store.ListView(ctx, ViewQuery{
		Query: Query{Search: "Nebenkostenabrechnung 2018", Limit: 1}, Filter: "With attachments",
	})
	if err != nil || page.Total != 1 || len(page.Messages) != 1 {
		t.Fatalf("expected one matching message with an attachment, got %d total and %d rows: %v", page.Total, len(page.Messages), err)
	}
	result := page.Messages[0]
	if result.RemoteID != "old-invoice" || result.Mailbox != "Archive" || len(result.Attachments) != 1 {
		t.Fatalf("unexpected archived search result: %+v", result)
	}
	attachment, file, err := store.MessageAttachment(ctx, result.ID, result.Attachments[0].ID)
	if err != nil {
		t.Fatal(err)
	}
	defer file.Close()
	got, err := io.ReadAll(file)
	if err != nil || attachment.Filename != filename || !bytes.Equal(got, content) {
		t.Fatalf("unexpected attachment %q or content: %v", attachment.Filename, err)
	}
}

func TestReplyToOlderMessageInLongConversationSurvivesRestart(t *testing.T) {
	store, _, service := openTest(t)
	const count, replyTo = 120, 80
	const conversation = "long-conversation"
	sender := Address{Email: "colleague@example.test"}
	date := time.Date(2025, 1, 1, 0, 0, 0, 0, time.UTC)
	messages := make([]Message, 0, count)
	references := make([]string, 0, count)
	for i := range count {
		messageID := fmt.Sprintf("<long-%03d@example.test>", i)
		message := Message{RemoteID: fmt.Sprintf("long-%03d", i), MessageID: messageID, From: sender,
			ConversationID: conversation, Mailbox: "Inbox", Subject: "Long conversation", BodyText: "Earlier discussion.",
			Date: date.Add(time.Duration(i) * time.Minute), References: slices.Clone(references)}
		if i > 0 {
			message.InReplyTo = references[i-1]
		}
		messages = append(messages, message)
		references = append(references, messageID)
	}
	if _, err := store.CacheBatch(ctx, "work", Batch{Cursor: "long-thread", Messages: messages}); err != nil {
		t.Fatal(err)
	}
	thread, err := store.Conversation(ctx, "work", conversation)
	if err != nil || len(thread) != count {
		t.Fatalf("expected %d original messages, got %d: %v", count, len(thread), err)
	}
	parent := thread[replyTo]
	reply, err := store.SaveDraft(ctx, Message{AccountID: "work", ReplySourceID: parent.ID,
		To: []Address{sender}, Subject: "Re: Long conversation", BodyText: "My reply to the earlier message."})
	if err != nil {
		t.Fatal(err)
	}
	job, err := store.Queue(ctx, reply.ID, "long-conversation-reply")
	if err != nil {
		t.Fatal(err)
	}
	var wire bytes.Buffer
	if err := store.WriteMessageMIME(ctx, &wire, job.Message); err != nil {
		t.Fatal(err)
	}
	encoded, err := mail.ReadMessage(&wire)
	if err != nil {
		t.Fatal(err)
	}
	if encoded.Header.Get("In-Reply-To") != parent.MessageID ||
		!slices.Equal(strings.Fields(encoded.Header.Get("References")), references[:replyTo+1]) {
		t.Fatal("wire headers did not reference the selected earlier message and its ancestors")
	}
	if sent, err := service.Flush(ctx); err != nil || sent != 1 {
		t.Fatalf("expected one delivery, got %d: %v", sent, err)
	}
	if err := store.Close(); err != nil {
		t.Fatal(err)
	}
	reopened, err := Open(store.path)
	if err != nil {
		t.Fatal(err)
	}
	defer reopened.Close()
	thread, err = reopened.Conversation(ctx, "work", conversation)
	if err != nil || len(thread) != count+1 {
		t.Fatalf("expected original history and reply after reopen, got %d: %v", len(thread), err)
	}
	last := thread[len(thread)-1]
	if last.ID != reply.ID || last.Mailbox != "Sent" || last.ReplySourceID != parent.ID || last.BodyText != reply.BodyText {
		t.Fatalf("reply did not remain in the original conversation: %+v", last)
	}
}
