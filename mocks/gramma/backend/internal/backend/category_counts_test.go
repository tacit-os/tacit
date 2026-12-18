package backend

import (
	"fmt"
	"slices"
	"testing"
)

// Each Gmail inbox category counts its mail as its list shows it, so the numbers above the list match the tab.
func TestCategoryCountsMatchTheirLists(t *testing.T) {
	s, _, _ := openTest(t)
	var batch []Message
	for i, labels := range [][]string{
		{"INBOX", "UNREAD", "CATEGORY_PERSONAL"},
		{"INBOX"},
		{"INBOX", "UNREAD", "CATEGORY_PROMOTIONS"},
		{"INBOX", "CATEGORY_PROMOTIONS"},
		{"INBOX", "UNREAD", "CATEGORY_SOCIAL"},
		{"INBOX", "CATEGORY_UPDATES"},
		{"INBOX", "SENT", "CATEGORY_PROMOTIONS"},
	} {
		m := incoming(fmt.Sprintf("gmail:category-%d", i))
		m.ConversationID = fmt.Sprintf("category-thread-%d", i)
		m.GmailLabels = labels
		m.Unread = slices.Contains(labels, "UNREAD")
		batch = append(batch, m)
	}
	if _, err := s.CacheBatch(ctx, "work", Batch{Messages: batch}); err != nil {
		t.Fatal(err)
	}
	counts, err := s.CategoryCounts(ctx)
	if err != nil {
		t.Fatal(err)
	}
	found := map[string]CategoryCount{}
	for _, count := range counts {
		if count.AccountID == "work" {
			found[count.Category] = count
		}
	}
	want := map[string][2]int{"personal": {1, 2}, "promotions": {1, 2}, "social": {1, 1}, "updates": {0, 1}}
	for category, numbers := range want {
		if found[category].Unread != numbers[0] || found[category].Total != numbers[1] {
			t.Errorf("%s: %+v, want %d unread of %d", category, found[category], numbers[0], numbers[1])
		}
		page, err := s.ListView(ctx, ViewQuery{Query: Query{AccountID: "work", Mailbox: "Inbox", Limit: 100}, Category: category})
		if err != nil || page.MessageTotal != found[category].Total {
			t.Errorf("%s list holds %d messages, counted %d: %v", category, page.MessageTotal, found[category].Total, err)
		}
	}
	if _, ok := found["forums"]; ok {
		t.Errorf("an empty category was counted: %+v", found["forums"])
	}
}

// An account says how many of its messages are on this computer, in every folder but drafts and the outbox.
func TestAccountsCountTheirMessages(t *testing.T) {
	s, _, _ := openTest(t)
	before, err := s.Accounts(ctx)
	if err != nil {
		t.Fatal(err)
	}
	count := func(accounts []Account) int {
		for _, account := range accounts {
			if account.ID == "work" {
				return account.MessageCount
			}
		}
		t.Fatal("no work account")
		return 0
	}
	archived := incoming("gmail:count-archived")
	archived.ConversationID, archived.Mailbox = "count-archived", "Archive"
	inbox := incoming("gmail:count-inbox")
	inbox.ConversationID = "count-inbox"
	if _, err := s.CacheBatch(ctx, "work", Batch{Messages: []Message{archived, inbox}}); err != nil {
		t.Fatal(err)
	}
	after, err := s.Accounts(ctx)
	if err != nil {
		t.Fatal(err)
	}
	if got := count(after) - count(before); got != 2 {
		t.Fatalf("counted %d new messages, want 2", got)
	}
}
