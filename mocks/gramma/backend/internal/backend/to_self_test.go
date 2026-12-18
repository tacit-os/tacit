package backend

import (
	"strings"
	"testing"
)

func TestMIMEMarksMailToOneself(t *testing.T) {
	for _, c := range []struct {
		to   string
		want bool
	}{
		{"Me <me.self+notes@googlemail.com>", true},
		{"other@example.test, MeSelf@Gmail.com", true},
		{"me@example.test", false},
	} {
		raw := "From: Me <meself@gmail.com>\r\nTo: " + c.to + "\r\nContent-Type: text/plain\r\n\r\nNote\r\n"
		m, err := ReadMIME(strings.NewReader(raw))
		if err != nil || m.ToSelf != c.want {
			t.Errorf("to %q: ToSelf %v, %v", c.to, m.ToSelf, err)
		}
	}
	if sameMailbox("me.self@example.test", "meself@example.test") {
		t.Error("dots matter outside Gmail")
	}
}

func TestMailToOneselfStaysInInboxAndSent(t *testing.T) {
	s, _, _ := openTest(t)
	self := incoming("gmail:to-self")
	self.ConversationID, self.Subject, self.ToSelf = "self-thread", "Selfneedle", true
	self.GmailLabels = []string{"INBOX", "SENT", "UNREAD"}
	reply := incoming("gmail:reply-in-inbox")
	reply.ConversationID, reply.Subject = "reply-thread", "Replyneedle"
	reply.GmailLabels = []string{"INBOX", "SENT"}
	before, err := s.MailboxCounts(ctx)
	if err != nil {
		t.Fatal(err)
	}
	if _, err := s.CacheBatch(ctx, "work", Batch{Messages: []Message{self, reply}}); err != nil {
		t.Fatal(err)
	}
	subjects := func(mailbox string) string {
		page, err := s.ListView(ctx, ViewQuery{Query: Query{AccountID: "work", Mailbox: mailbox, Limit: 100}})
		if err != nil || page.Total > 100 {
			t.Fatal(page.Total, err)
		}
		var found []string
		for _, m := range page.Messages {
			if strings.HasSuffix(m.Subject, "needle") {
				found = append(found, m.Subject)
			}
		}
		return strings.Join(found, ",")
	}
	if got := subjects("Inbox"); got != "Selfneedle" {
		t.Errorf("inbox: %q", got)
	}
	if got := subjects("Sent"); !strings.Contains(got, "Selfneedle") || !strings.Contains(got, "Replyneedle") {
		t.Errorf("sent: %q", got)
	}
	after, err := s.MailboxCounts(ctx)
	if err != nil {
		t.Fatal(err)
	}
	total := func(counts []MailboxCount, mailbox string) int {
		for _, count := range counts {
			if count.AccountID == "work" && count.Mailbox == mailbox {
				return count.Total
			}
		}
		return 0
	}
	if total(after, "Inbox")-total(before, "Inbox") != 1 || total(after, "Sent")-total(before, "Sent") != 2 {
		t.Errorf("counts: inbox +%d, sent +%d", total(after, "Inbox")-total(before, "Inbox"), total(after, "Sent")-total(before, "Sent"))
	}
}
