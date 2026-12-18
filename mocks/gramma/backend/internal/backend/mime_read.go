package backend

import (
	"bytes"
	"html"
	"io"
	"mime"
	"strings"
	"unicode/utf16"

	"github.com/emersion/go-message"
	_ "github.com/emersion/go-message/charset"
	"github.com/emersion/go-message/mail"
)

// ReadMIME decodes a wire message. The provider supplies account, remote ID and folder.
func ReadMIME(r io.Reader) (Message, error) {
	wire, err := message.Read(r)
	if err != nil {
		return Message{}, err
	}
	var m Message
	m.Importance = strings.ToLower(strings.TrimSpace(wire.Header.Get("Importance")))
	autoSubmitted := strings.TrimSpace(wire.Header.Get("Auto-Submitted"))
	m.Automated = wire.Header.Get("List-Id") != "" ||
		(autoSubmitted != "" && !strings.EqualFold(autoSubmitted, "no"))
	m.MessageID = strings.TrimSpace(wire.Header.Get("Message-ID"))
	m.InReplyTo = strings.TrimSpace(wire.Header.Get("In-Reply-To"))
	m.References = strings.Fields(wire.Header.Get("References"))
	m.Headers = headerFields(wire.Header)
	m.Unsubscribe = listUnsubscribe(wire.Header)
	header := mail.Header{Header: wire.Header}
	m.Subject, err = header.Subject()
	if err != nil {
		return m, err
	}
	m.Date, _ = header.Date()
	addresses := func(field string) ([]Address, error) {
		if wire.Header.Get(field) == "" {
			return nil, nil
		}
		list, err := header.AddressList(field)
		var result []Address
		for _, address := range list {
			result = append(result, Address{Name: address.Name, Email: address.Address})
		}
		return result, err
	}
	from, err := addresses("From")
	if err != nil || len(from) != 1 {
		return m, ErrInvalid
	}
	m.From = from[0]
	if m.To, err = addresses("To"); err != nil {
		return m, err
	}
	if m.Cc, err = addresses("Cc"); err != nil {
		return m, err
	}
	if m.Bcc, err = addresses("Bcc"); err != nil {
		return m, err
	}
	for _, list := range [][]Address{m.To, m.Cc, m.Bcc} {
		for _, address := range list {
			m.ToSelf = m.ToSelf || sameMailbox(address.Email, m.From.Email)
		}
	}
	inline := map[string]string{}
	// In multipart/mixed the parts follow one another: Apple Mail sends a picture placed in the text as an HTML
	// piece, the picture and the next HTML piece. Elsewhere a later text part is an alternative to an earlier one.
	var readPart func(*message.Entity, int, bool) error
	readPart = func(part *message.Entity, depth int, inMixed bool) error {
		if depth > 32 {
			return ErrInvalid
		}
		header := part.Header
		contentType := header.Get("Content-Type")
		if contentType == "" {
			contentType = "text/plain"
		}
		kind, params, err := header.ContentType()
		if err != nil {
			return err
		}
		if parts := part.MultipartReader(); parts != nil {
			defer parts.Close()
			for {
				child, err := parts.NextPart()
				if err == io.EOF {
					return nil
				}
				if err != nil {
					return err
				}
				if err := readPart(child, depth+1, kind == "multipart/mixed"); err != nil {
					return err
				}
			}
		}
		disposition, values, _ := mime.ParseMediaType(header.Get("Content-Disposition"))
		name := values["filename"]
		if name == "" {
			name = params["name"]
		}
		cid := strings.Trim(header.Get("Content-ID"), " <>")
		data, err := io.ReadAll(io.LimitReader(part.Body, MaxAttachmentSize+1))
		if err != nil {
			return err
		}
		if int64(len(data)) > MaxAttachmentSize {
			return ErrTooLarge
		}
		if name == "" && disposition != "attachment" && (kind == "text/plain" || kind == "text/html") {
			text := string(bytes.ReplaceAll(data, []byte("\r\n"), []byte("\n")))
			body := &m.BodyText
			if kind == "text/html" {
				body = &m.BodyHTML
			}
			switch {
			case inMixed && strings.TrimSpace(text) != "" && kind == "text/html":
				*body = appendHTML(*body, text)
			case inMixed && strings.TrimSpace(text) != "" && *body != "":
				*body = strings.TrimRight(*body, "\n") + "\n\n" + strings.TrimLeft(text, "\n")
			case strings.TrimSpace(text) != "" || *body == "":
				*body = text
			}
			return nil
		}
		// An event: kept to show above the text. The calendar part of an invitation's alternatives is that event
		// once more in another form, not a file the sender attached; a named .ics stays as the file it is.
		if kind == "text/calendar" || kind == "application/ics" || strings.HasSuffix(strings.ToLower(name), ".ics") {
			if m.Invitation == nil {
				m.Invitation = readInvitation(data)
			}
			if name == "" && disposition != "attachment" {
				return nil
			}
		}
		if name == "" {
			name = "attachment"
		}
		// A remote filename is only a label. Path separators and control
		// characters must not make an otherwise readable mail fail to import.
		name = strings.Map(func(r rune) rune {
			if r == '/' || r == '\\' || r < 32 || r == 127 {
				return '_'
			}
			return r
		}, name)
		if !validAttachment(name, contentType) {
			name = "attachment"
			contentType = mime.FormatMediaType(kind, nil)
			if !validAttachment(name, contentType) {
				contentType = "application/octet-stream"
			}
		}
		file := Attachment{ID: id(), Filename: name, MediaType: contentType, Size: len(data), Data: data}
		if cid != "" {
			inline[cid] = file.ID
		}
		// A picture between the HTML pieces of a mixed body shows where it was placed, unless the HTML names it.
		if inMixed && disposition == "inline" && strings.HasPrefix(kind, "image/") && m.BodyHTML != "" &&
			(cid == "" || !strings.Contains(m.BodyHTML, "cid:"+cid)) {
			m.BodyHTML = appendHTML(m.BodyHTML, `<img src="cid:`+file.ID+`" alt="`+html.EscapeString(name)+`">`)
		}
		// A plain-text body has no markup to hold the picture, so it keeps its place in the text instead.
		if inMixed && disposition == "inline" && strings.HasPrefix(kind, "image/") && m.BodyHTML == "" &&
			strings.TrimSpace(m.BodyText) != "" {
			file.TextOffset = len(utf16.Encode([]rune(strings.TrimRight(m.BodyText, "\n"))))
		}
		m.Attachments = append(m.Attachments, file)
		return nil
	}
	if err = readPart(wire, 0, false); err != nil {
		return m, err
	}
	for cid, id := range inline {
		for _, quote := range []string{"\"", "'"} {
			m.BodyHTML = strings.ReplaceAll(m.BodyHTML, "cid:"+cid+quote, "cid:"+id+quote)
		}
	}
	return m, nil
}

// sameMailbox compares addresses as Gmail delivers them: googlemail.com is gmail.com, and Gmail ignores dots and
// a +tag in the name.
// maxHeaderBytes bounds the header kept for one mail; a header longer than this is cut after its last whole field.
const maxHeaderBytes = 64 << 10

// headerFields lists the top-level header fields in the order they arrived, under the names they were sent with.
func headerFields(h message.Header) []HeaderField {
	var result []HeaderField
	total := 0
	for fields := h.Fields(); fields.Next(); {
		name := fields.Key()
		if raw, err := fields.Raw(); err == nil {
			if colon := bytes.IndexByte(raw, ':'); colon > 0 {
				name = strings.TrimSpace(string(raw[:colon]))
			}
		}
		value, err := fields.Text()
		if err != nil {
			value = fields.Value()
		}
		value = strings.Join(strings.Fields(value), " ")
		if total += len(name) + len(value); total > maxHeaderBytes {
			break
		}
		result = append(result, HeaderField{Name: name, Value: value})
	}
	return result
}

func sameMailbox(a, b string) bool {
	canonical := func(address string) string {
		name, domain, ok := strings.Cut(strings.ToLower(strings.TrimSpace(address)), "@")
		if !ok {
			return ""
		}
		if domain == "googlemail.com" {
			domain = "gmail.com"
		}
		if domain == "gmail.com" {
			name, _, _ = strings.Cut(strings.ReplaceAll(name, ".", ""), "+")
		}
		return name + "@" + domain
	}
	return canonical(a) != "" && canonical(a) == canonical(b)
}

// appendHTML puts the body of an HTML piece at the end of the body built so far, so the result stays one document.
func appendHTML(body, piece string) string {
	if body == "" {
		return piece
	}
	lower := strings.ToLower(piece)
	if start := strings.Index(lower, "<body"); start >= 0 {
		if open := strings.IndexByte(lower[start:], '>'); open >= 0 {
			piece = piece[start+open+1:]
			if end := strings.LastIndex(strings.ToLower(piece), "</body"); end >= 0 {
				piece = piece[:end]
			}
		}
	}
	if end := strings.LastIndex(strings.ToLower(body), "</body"); end >= 0 {
		return body[:end] + piece + body[end:]
	}
	return body + piece
}
