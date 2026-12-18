package backend

import (
	"context"
	"database/sql"
	"errors"
	"io"
	"net/http"
	"net/mail"
	"net/url"
	"strings"
	"time"

	"github.com/emersion/go-message"
)

// listUnsubscribe reads List-Unsubscribe: angle-bracketed addresses, HTTPS and mailto ones kept, the first of each.
// One-click is offered only with List-Unsubscribe-Post and an HTTPS address, as RFC 8058 asks.
func listUnsubscribe(h message.Header) *Unsubscribe {
	var u Unsubscribe
	for _, part := range strings.Split(h.Get("List-Unsubscribe"), ",") {
		raw := strings.Trim(strings.TrimSpace(part), "<>")
		parsed, err := url.Parse(raw)
		if err != nil {
			continue
		}
		switch strings.ToLower(parsed.Scheme) {
		case "https":
			if u.URL == "" && parsed.Host != "" && parsed.User == nil {
				u.URL = raw
			}
		case "mailto":
			if u.Mail == "" && parsed.Opaque != "" {
				u.Mail = raw
			}
		}
	}
	if u.URL == "" && u.Mail == "" {
		return nil
	}
	u.OneClick = u.URL != "" && strings.EqualFold(strings.Join(strings.Fields(h.Get("List-Unsubscribe-Post")), ""),
		"List-Unsubscribe=One-Click")
	// The list is named by List-Id; without one, by the sender.
	u.List = strings.ToLower(strings.TrimSpace(h.Get("List-Id")))
	if start, end := strings.LastIndex(u.List, "<"), strings.LastIndex(u.List, ">"); start >= 0 && end > start {
		u.List = u.List[start+1 : end]
	}
	if u.List == "" {
		if from, err := mail.ParseAddress(h.Get("From")); err == nil {
			u.List = strings.ToLower(from.Address)
		}
	}
	return &u
}

// UnsubscribeResult says what grammad did: left the list itself, or found only a page the person must open.
type UnsubscribeResult struct {
	Done bool   `json:"done"`
	Open string `json:"open,omitempty"`
}

const unsubscribedPrefix = "unsubscribed:"

func unsubscribedKey(m Message) string {
	return unsubscribedPrefix + m.AccountID + ":" + m.Unsubscribe.List
}

// Unsubscribe takes the account off the list that sent a mail: by one-click HTTPS where the list offers it, else by
// writing to its address, else it returns the list's page to open. Only a list grammad left itself is remembered.
func (s *Service) Unsubscribe(ctx context.Context, messageID string) (UnsubscribeResult, error) {
	m, err := s.Store.Get(ctx, messageID)
	if err != nil {
		return UnsubscribeResult{}, err
	}
	u := m.Unsubscribe
	if u == nil || u.List == "" {
		return UnsubscribeResult{}, ErrInvalid
	}
	result := UnsubscribeResult{Done: true}
	switch {
	case u.OneClick:
		err = s.Store.unsubscribeOneClick(ctx, u.URL)
	case u.Mail != "":
		err = s.unsubscribeByMail(ctx, m)
	default:
		result = UnsubscribeResult{Open: u.URL}
	}
	if err != nil || !result.Done {
		return result, err
	}
	_, err = s.Store.db.ExecContext(ctx, `INSERT INTO metadata(key,value) VALUES(?,?) ON CONFLICT(key) DO UPDATE SET value=excluded.value`,
		unsubscribedKey(m), time.Now().UTC().Format(time.RFC3339))
	return result, err
}

// unsubscribeOneClick posts the one-click body through the same guarded client as remote images: HTTPS to public
// addresses only, no cookies, nothing about the person beyond what the address itself carries.
func (s *Store) unsubscribeOneClick(ctx context.Context, address string) error {
	request, err := http.NewRequestWithContext(ctx, http.MethodPost, address, strings.NewReader("List-Unsubscribe=One-Click"))
	if err != nil {
		return ErrInvalid
	}
	request.Header.Set("Content-Type", "application/x-www-form-urlencoded")
	response, err := s.remoteImagesHTTP.Do(request)
	if err != nil {
		return err
	}
	defer response.Body.Close()
	io.Copy(io.Discard, io.LimitReader(response.Body, 64<<10))
	if response.StatusCode < 200 || response.StatusCode > 299 {
		return errors.New("the list did not accept the unsubscribe: " + response.Status)
	}
	return nil
}

// unsubscribeByMail writes to the list's address from the account the mail came to, with the subject and text the
// mailto address asks for, and queues it like any other mail.
func (s *Service) unsubscribeByMail(ctx context.Context, m Message) error {
	parsed, err := url.Parse(m.Unsubscribe.Mail)
	if err != nil {
		return ErrInvalid
	}
	to, err := url.PathUnescape(parsed.Opaque)
	if err != nil || !validAddress(Address{Email: to}) {
		return ErrInvalid
	}
	account, err := s.Store.Account(ctx, m.AccountID)
	if err != nil {
		return err
	}
	query := parsed.Query()
	subject := strings.Join(strings.Fields(query.Get("subject")), " ")
	if subject == "" {
		subject = "unsubscribe"
	}
	body := query.Get("body")
	if body == "" {
		body = "unsubscribe"
	}
	draft, err := s.Store.SaveDraft(ctx, Message{AccountID: m.AccountID, ConversationID: id(),
		From: Address{Email: account.Email}, To: []Address{{Email: to}},
		Subject: subject, BodyText: body})
	if err != nil {
		return err
	}
	_, err = s.Store.Queue(ctx, draft.ID, "unsubscribe:"+draft.ID)
	return err
}

// MarkUnsubscribed sets Unsubscribed on mail from lists this account has left.
func (s *Store) MarkUnsubscribed(ctx context.Context, m *Message) error {
	if m.Unsubscribe == nil || m.Unsubscribe.List == "" {
		return nil
	}
	var value string
	err := s.db.QueryRowContext(ctx, `SELECT value FROM metadata WHERE key=?`, unsubscribedKey(*m)).Scan(&value)
	if errors.Is(err, sql.ErrNoRows) {
		return nil
	}
	m.Unsubscribed = err == nil
	return err
}
