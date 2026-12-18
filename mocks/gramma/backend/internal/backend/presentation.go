package backend

import (
	"slices"
	"strings"
)

// The inbox categories a provider can sort mail into, by the names the UI knows, and Gmail's label for each.
var (
	inboxCategories = []string{"personal", "promotions", "social", "updates"}
	categoryLabels  = map[string]string{
		"personal":   "CATEGORY_PERSONAL",
		"promotions": "CATEGORY_PROMOTIONS",
		"social":     "CATEGORY_SOCIAL",
		"updates":    "CATEGORY_UPDATES",
		"forums":     "CATEGORY_FORUMS",
	}
)

// Present turns a message's provider marks into what the UI reads: Gmail's star and importance into flagged and
// important, its category label into a category, and a sent copy Gmail files in the inbox into sent_copy. The labels
// themselves stay in the backend.
func Present(m Message) Message {
	labels := m.GmailLabels
	if len(labels) > 0 || strings.HasPrefix(m.RemoteID, "gmail:") {
		m.Category = "personal"
		if !slices.Contains(labels, categoryLabels["personal"]) {
			for _, name := range []string{"promotions", "social", "updates", "forums"} {
				if slices.Contains(labels, categoryLabels[name]) {
					m.Category = name
					break
				}
			}
		}
	}
	m.Flagged = m.Flagged || slices.Contains(labels, "STARRED")
	m.Important = m.Important || slices.Contains(labels, "IMPORTANT")
	m.SentCopy = m.Mailbox == "Inbox" && slices.Contains(labels, "SENT")
	m.GmailLabels, m.GmailHistoryID = nil, ""
	return m
}
