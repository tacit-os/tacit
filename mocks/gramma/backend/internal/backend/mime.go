package backend

import (
	"context"
	"html"
	"io"
	"mime"
	"net/mail"
	"sort"
	"strings"
	"time"
	"unicode/utf16"

	"github.com/emersion/go-message"
	"tacit.local/quotedbody"
)

// WriteMIME serializes a queued message for a transport. Bcc belongs in the
// transport envelope and is deliberately omitted from the wire headers.
func WriteMIME(w io.Writer, m Message, open func(Attachment) (io.ReadCloser, error)) error {
	for _, value := range append([]string{m.MessageID, m.InReplyTo}, m.References...) {
		if strings.ContainsAny(value, "\r\n") {
			return ErrInvalid
		}
	}
	var header message.Header
	addresses := func(values []Address) string {
		out := make([]string, 0, len(values))
		for _, a := range values {
			out = append(out, (&mail.Address{Name: a.Name, Address: a.Email}).String())
		}
		return strings.Join(out, ", ")
	}
	headers := [][2]string{
		{"From", addresses([]Address{m.From})}, {"To", addresses(m.To)}, {"Cc", addresses(m.Cc)},
		{"Date", m.Date.Format(time.RFC1123Z)}, {"Subject", mime.QEncoding.Encode("UTF-8", m.Subject)},
		{"Message-ID", m.MessageID}, {"In-Reply-To", m.InReplyTo}, {"References", strings.Join(m.References, " ")},
		{"MIME-Version", "1.0"}, {"Content-Type", "multipart/mixed"},
	}
	for _, field := range headers {
		if strings.ContainsAny(field[1], "\r\n") {
			return ErrInvalid
		}
		if field[1] != "" {
			header.Set(field[0], field[1])
		}
	}
	mixed, err := message.CreateWriter(w, header)
	if err != nil {
		return err
	}
	writePart := func(parent *message.Writer, header message.Header, source io.Reader) error {
		header.Set("Content-Transfer-Encoding", "base64")
		part, err := parent.CreatePart(header)
		if err != nil {
			return err
		}
		if _, err := io.Copy(part, source); err != nil {
			return err
		}
		return part.Close()
	}
	nested := func(parent *message.Writer, kind string) (*message.Writer, error) {
		var header message.Header
		header.Set("Content-Type", kind)
		return parent.CreatePart(header)
	}
	attachment := func(parent *message.Writer, file Attachment, inline bool) error {
		var header message.Header
		if strings.ContainsAny(file.MediaType+file.ID, "\r\n") {
			return ErrInvalid
		}
		header.Set("Content-Type", file.MediaType)
		disposition := "attachment"
		if inline {
			disposition = "inline"
			header.Set("Content-ID", "<"+file.ID+">")
		}
		header.Set("Content-Disposition", mime.FormatMediaType(disposition, map[string]string{"filename": file.Filename}))
		reader, err := open(file)
		if err != nil {
			return err
		}
		defer reader.Close()
		return writePart(parent, header, reader)
	}
	textPart := func(parent *message.Writer, kind, content string) error {
		var header message.Header
		header.Set("Content-Type", kind+"; charset=utf-8")
		content = strings.ReplaceAll(strings.ReplaceAll(content, "\r\n", "\n"), "\n", "\r\n")
		return writePart(parent, header, strings.NewReader(content))
	}
	m = formatForward(m)
	isInline := func(file Attachment) bool {
		return strings.Contains(m.BodyHTML, "cid:"+file.ID+"\"") || strings.Contains(m.BodyHTML, "cid:"+file.ID+"'")
	}
	if m.BodyHTML == "" {
		if err := textPart(mixed, "text/plain", m.BodyText); err != nil {
			return err
		}
	} else {
		alternatives, err := nested(mixed, "multipart/alternative")
		if err != nil {
			return err
		}
		if err = textPart(alternatives, "text/plain", m.BodyText); err != nil {
			return err
		}
		related, err := nested(alternatives, "multipart/related")
		if err != nil {
			return err
		}
		if err = textPart(related, "text/html", m.BodyHTML); err != nil {
			return err
		}
		for _, file := range m.Attachments {
			if isInline(file) {
				if err = attachment(related, file, true); err != nil {
					return err
				}
			}
		}
		if err = related.Close(); err != nil {
			return err
		}
		if err = alternatives.Close(); err != nil {
			return err
		}
	}
	for _, file := range m.Attachments {
		if !isInline(file) {
			if err := attachment(mixed, file, false); err != nil {
				return err
			}
		}
	}
	return mixed.Close()
}

// WriteMessageMIME resolves attachment references from the local blob store.
func (s *Store) WriteMessageMIME(ctx context.Context, w io.Writer, m Message) error {
	return WriteMIME(w, m, func(a Attachment) (io.ReadCloser, error) {
		_, file, err := s.OpenAttachment(ctx, m.AccountID, a.ID)
		if err != nil {
			return nil, err
		}
		return file, nil
	})
}

// forwardedPictures renders the forwarded text with its pictures where they were sent. In a forward draft a
// picture's TextOffset counts UTF-16 units from the forward header, so text written above it does not move it.
func forwardedPictures(history string, files []Attachment, plainHTML func(string) string) string {
	var pictures []Attachment
	for _, file := range files {
		if file.TextOffset > 0 && strings.HasPrefix(file.MediaType, "image/") {
			pictures = append(pictures, file)
		}
	}
	sort.SliceStable(pictures, func(i, j int) bool { return pictures[i].TextOffset < pictures[j].TextOffset })
	var out strings.Builder
	start, units := 0, 0
	for index, r := range history {
		for len(pictures) > 0 && units >= pictures[0].TextOffset {
			out.WriteString(plainHTML(history[start:index]))
			out.WriteString(`<img src="cid:` + pictures[0].ID + `" alt="` + html.EscapeString(pictures[0].Filename) + `">`)
			start, pictures = index, pictures[1:]
		}
		units += utf16.RuneLen(r)
	}
	out.WriteString(plainHTML(history[start:]))
	// A picture whose place an edit has cut away follows the text.
	for _, picture := range pictures {
		out.WriteString(`<img src="cid:` + picture.ID + `" alt="` + html.EscapeString(picture.Filename) + `">`)
	}
	return out.String()
}

// formatForward applies quotation semantics only to the wire copy, so drafts
// stay editable as they were written.
func formatForward(m Message) Message {
	offset := quotedbody.ForwardOffset(m.BodyText)
	if offset < 0 {
		return m
	}
	intro, history := m.BodyText[:offset], m.BodyText[offset:]
	if m.BodyHTML == "" {
		plainHTML := func(text string) string {
			text = strings.ReplaceAll(strings.ReplaceAll(text, "\r\n", "\n"), "\r", "\n")
			return strings.ReplaceAll(html.EscapeString(text), "\n", "<br>")
		}
		m.BodyHTML = plainHTML(strings.TrimRight(intro, "\r\n")) +
			`<blockquote type="cite">` + forwardedPictures(history, m.Attachments, plainHTML) + "</blockquote>"
	} else {
		m.BodyHTML = quotedbody.WrapForwardHTML(m.BodyHTML)
	}
	lines := strings.Split(strings.ReplaceAll(history, "\r\n", "\n"), "\n")
	for i, line := range lines {
		lines[i] = strings.TrimRight("> "+line, " ")
	}
	m.BodyText = intro + strings.Join(lines, "\n")
	return m
}
