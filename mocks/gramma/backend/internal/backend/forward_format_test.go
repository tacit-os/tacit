package backend

import (
	"bytes"
	"io"
	"strings"
	"testing"
	"time"

	"tacit.local/quotedbody"
)

func TestPlainForwardPreservesShortIntroductionAndQuotesOriginal(t *testing.T) {
	body := "OK <&>\r\n\r\n---------- Forwarded message ----------\r\nFrom: Example <sender@example.test>\r\nSubject: Review\r\n\r\nOriginal text"
	parts := quotedbody.SplitText(body)
	if len(parts) != 2 || strings.TrimSpace(parts[0].Content) != "OK <&>" || !strings.HasSuffix(parts[1].Content, "Original text") {
		t.Fatalf("reader split: %#v", parts)
	}
	var wire bytes.Buffer
	m := Message{From: Address{Email: "me@example.test"}, Date: time.Now(), BodyText: body}
	if err := WriteMIME(&wire, m, nil); err != nil {
		t.Fatal(err)
	}
	got, err := ReadMIME(&wire)
	if err != nil {
		t.Fatal(err)
	}
	if !strings.Contains(got.BodyHTML, "OK &lt;&amp;&gt;") ||
		!strings.Contains(got.BodyHTML, `<blockquote type="cite">`) ||
		strings.Contains(got.BodyHTML, "font-family") ||
		!strings.Contains(got.BodyText, "\n> Original text") {
		t.Fatalf("unexpected forward: %q / %q", got.BodyText, got.BodyHTML)
	}
}

func TestRichForwardQuotesOriginalWithoutReplacingFormatting(t *testing.T) {
	m := formatForward(Message{
		BodyText: "OK\n\n---------- Forwarded message ----------\nFrom: sender@example.test\nSubject: Review\n\nOriginal",
		BodyHTML: `<p><strong>OK</strong></p><p></p><p>---------- Forwarded message ----------</p><p>From: sender@example.test</p><p>Subject: Review</p><p><em>Original</em></p>`,
	})
	if !strings.HasPrefix(m.BodyHTML, `<p><strong>OK</strong></p><p></p><blockquote type="cite"><p>----`) ||
		!strings.HasSuffix(m.BodyHTML, "<em>Original</em></p></blockquote>") {
		t.Fatalf("unexpected rich forward: %s", m.BodyHTML)
	}
	if got := formatForward(m); got.BodyHTML != m.BodyHTML || got.BodyText != m.BodyText {
		t.Fatal("formatting a forward again changed its contents")
	}
}

func TestPlainForwardKeepsPicturesWhereTheyWereSent(t *testing.T) {
	header := "---------- Forwarded message ----------\nFrom: Sender <sender@example.test>\nSubject: Förm\n\n"
	original := "Hello,\n\nFörm:\n\nMileage: 1000 km"
	place := len([]rune(header)) + len([]rune("Hello,\n\nFörm:"))
	m := Message{From: Address{Email: "me@example.test"}, Date: time.Now(),
		BodyText: "Written above it later\n\n" + header + original,
		Attachments: []Attachment{{ID: "form", Filename: "form.png", MediaType: "image/png", Size: 8, TextOffset: place},
			{ID: "terms", Filename: "terms.pdf", MediaType: "application/pdf", Size: 8}}}
	var wire bytes.Buffer
	open := func(Attachment) (io.ReadCloser, error) { return io.NopCloser(strings.NewReader("12345678")), nil }
	if err := WriteMIME(&wire, m, open); err != nil {
		t.Fatal(err)
	}
	if !strings.Contains(wire.String(), "multipart/related") {
		t.Fatal("the picture is not sent with the HTML that shows it")
	}
	got, err := ReadMIME(&wire)
	if err != nil {
		t.Fatal(err)
	}
	picture := strings.Index(got.BodyHTML, `<img src="cid:`)
	if picture < 0 || picture < strings.Index(got.BodyHTML, "Förm:") || picture > strings.Index(got.BodyHTML, "Mileage") ||
		strings.Count(got.BodyHTML, "<img") != 1 {
		t.Fatalf("picture out of place: %s", got.BodyHTML)
	}
	if len(got.Attachments) != 2 || strings.Contains(got.BodyHTML, "cid:"+got.Attachments[1].ID) {
		t.Fatalf("attachments: %+v", got.Attachments)
	}
}

func TestForwardDraftKeepsThePlaceOfItsPicture(t *testing.T) {
	s, _, _ := openTest(t)
	d, err := s.SaveDraft(ctx, Message{AccountID: "work", BodyText: "Forward",
		Attachments: []Attachment{{Filename: "form.png", MediaType: "image/png", Data: []byte("12345678"), TextOffset: 42}}})
	if err != nil {
		t.Fatal(err)
	}
	d.Attachments = []Attachment{{ID: d.Attachments[0].ID, TextOffset: 42}}
	if d, err = s.SaveDraft(ctx, d); err != nil {
		t.Fatal(err)
	}
	got, err := s.Get(ctx, d.ID)
	if err != nil || len(got.Attachments) != 1 || got.Attachments[0].TextOffset != 42 {
		t.Fatalf("draft picture: %+v %v", got.Attachments, err)
	}
}
