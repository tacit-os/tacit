package backend

import (
	"strings"
	"testing"
)

func TestMIMEEmptyPartDoesNotReplaceBody(t *testing.T) {
	raw := "From: Sender <sender@example.test>\r\n" +
		"Content-Type: multipart/mixed; boundary=reply\r\n\r\n" +
		"--reply\r\nContent-Type: text/plain\r\n\r\nOK\r\n" +
		"--reply\r\nContent-Type: text/plain\r\n\r\n\r\n\r\n" +
		"--reply\r\nContent-Type: application/pdf\r\n" +
		"Content-Disposition: attachment; filename=reply.pdf\r\n\r\nPDF\r\n--reply--\r\n"
	msg, err := ReadMIME(strings.NewReader(raw))
	if err != nil {
		t.Fatal(err)
	}
	if msg.BodyText != "OK" || len(msg.Attachments) != 1 {
		t.Fatalf("decoded body %q with %d attachments", msg.BodyText, len(msg.Attachments))
	}
}

func TestMIMEPictureBetweenHTMLPiecesKeepsWholeBody(t *testing.T) {
	// Apple Mail sends a picture placed in the text as HTML piece, picture, HTML piece.
	raw := "From: Sender <sender@example.test>\r\n" +
		"Content-Type: multipart/alternative; boundary=alt\r\n\r\n" +
		"--alt\r\nContent-Type: text/plain\r\n\r\nHello,\r\nhere is the form:\r\n\r\nMileage: 1000\r\n" +
		"--alt\r\nContent-Type: multipart/mixed; boundary=mix\r\n\r\n" +
		"--mix\r\nContent-Type: text/html\r\n\r\n<html><head><style>p{margin:0}</style></head><body><p>Hello,</p><p>here is the form:</p></body></html>\r\n" +
		"--mix\r\nContent-Type: image/png; name=form.png\r\nContent-Disposition: inline; filename=form.png\r\n" +
		"Content-Id: <form@example.test>\r\n\r\nPNG\r\n" +
		"--mix\r\nContent-Type: text/html\r\n\r\n<html><head></head><body><p>Mileage: 1000</p></body></html>\r\n" +
		"--mix\r\nContent-Type: application/pdf\r\nContent-Disposition: attachment; filename=terms.pdf\r\n\r\nPDF\r\n" +
		"--mix--\r\n--alt--\r\n"
	msg, err := ReadMIME(strings.NewReader(raw))
	if err != nil {
		t.Fatal(err)
	}
	if len(msg.Attachments) != 2 {
		t.Fatalf("attachments: %d", len(msg.Attachments))
	}
	picture := `<img src="cid:` + msg.Attachments[0].ID + `" alt="form.png">`
	want := "<html><head><style>p{margin:0}</style></head><body><p>Hello,</p><p>here is the form:</p>" +
		picture + "<p>Mileage: 1000</p></body></html>"
	if msg.BodyHTML != want {
		t.Fatalf("html:\n%s\nwant:\n%s", msg.BodyHTML, want)
	}
	if !strings.HasPrefix(msg.BodyText, "Hello,") || !strings.Contains(msg.BodyText, "Mileage: 1000") {
		t.Fatalf("text: %q", msg.BodyText)
	}
}

func TestMIMEPlainPiecesInMixedFollowEachOther(t *testing.T) {
	raw := "From: Sender <sender@example.test>\r\n" +
		"Content-Type: multipart/mixed; boundary=mix\r\n\r\n" +
		"--mix\r\nContent-Type: text/plain\r\n\r\nBody\r\n" +
		"--mix\r\nContent-Type: text/plain\r\n\r\nList footer\r\n--mix--\r\n"
	msg, err := ReadMIME(strings.NewReader(raw))
	if err != nil {
		t.Fatal(err)
	}
	if msg.BodyText != "Body\n\nList footer" {
		t.Fatalf("text: %q", msg.BodyText)
	}
}

func TestMIMEPictureBetweenPlainPiecesKeepsItsPlace(t *testing.T) {
	// Apple Mail sends a picture placed in plain text as a text piece, the picture and the next text piece.
	raw := "From: Sender <sender@example.test>\r\n" +
		"Content-Type: multipart/mixed; boundary=mix\r\n\r\n" +
		"--mix\r\nContent-Type: text/plain; charset=utf-8\r\n\r\nHello,\r\n\r\nFörm:\r\n\r\n" +
		"--mix\r\nContent-Disposition: inline; filename=form.png\r\nContent-Type: image/png\r\n" +
		"Content-Transfer-Encoding: base64\r\n\r\niVBORw0KGgo=\r\n" +
		"--mix\r\nContent-Type: text/plain; charset=utf-8\r\n\r\n\r\n\r\nMileage: 1000 km\r\n--mix--\r\n"
	msg, err := ReadMIME(strings.NewReader(raw))
	if err != nil {
		t.Fatal(err)
	}
	if msg.BodyHTML != "" || msg.BodyText != "Hello,\n\nFörm:\n\nMileage: 1000 km" {
		t.Fatalf("body: %q %q", msg.BodyHTML, msg.BodyText)
	}
	if len(msg.Attachments) != 1 || msg.Attachments[0].TextOffset != len("Hello,\n\nFörm:")-1 {
		t.Fatalf("picture: %+v", msg.Attachments)
	}

	s, _, _ := openTest(t)
	msg.AccountID, msg.RemoteID, msg.ConversationID, msg.Mailbox = "work", "picture-in-text", "picture-in-text", "Inbox"
	if _, err := s.CacheBatch(ctx, "work", Batch{Messages: []Message{msg}}); err != nil {
		t.Fatal(err)
	}
	page, err := s.List(ctx, Query{Limit: 100, Mailbox: "Inbox"})
	if err != nil {
		t.Fatal(err)
	}
	for _, listed := range page.Messages {
		if listed.RemoteID == "picture-in-text" {
			stored, err := s.Get(ctx, listed.ID)
			if err != nil || len(stored.Attachments) != 1 || stored.Attachments[0].TextOffset != msg.Attachments[0].TextOffset {
				t.Fatalf("stored picture: %+v %v", stored.Attachments, err)
			}
			return
		}
	}
	t.Fatal("message was not cached")
}
