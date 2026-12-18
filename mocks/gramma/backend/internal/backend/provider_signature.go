package backend

import (
	"context"
	"html"
	"regexp"
	"strings"
)

// ProviderSignature is the signature set up at the provider for the account's address: a Fastmail identity's, over
// JMAP. Other providers give none: IMAP has no signatures, and Gmail's API does not show those made in Gmail itself.
// Text only, for now: the signature field is plain text, so an HTML signature is turned into its lines.
func (m *ManagedAccounts) ProviderSignature(ctx context.Context, id string) (string, error) {
	account, err := m.store.Account(ctx, id)
	if err != nil {
		return "", err
	}
	if account.Provider != ManagedJMAP {
		return "", nil
	}
	box, err := m.fastmailMailbox(ctx, account)
	if err != nil {
		return "", err
	}
	identities, err := box.identities(ctx)
	if err != nil {
		return "", err
	}
	for _, identity := range identities {
		if strings.EqualFold(identity.Email, account.Email) {
			if strings.TrimSpace(identity.TextSignature) != "" {
				return strings.TrimSpace(identity.TextSignature), nil
			}
			return signatureText(identity.HTMLSignature), nil
		}
	}
	return "", nil
}

var (
	signatureBreaks = regexp.MustCompile(`(?i)<br\s*/?>|</(p|div|li|tr|h[1-6])>`)
	signatureTags   = regexp.MustCompile(`(?s)<[^>]*>`)
	signatureBlank  = regexp.MustCompile(`\n{3,}`)
)

// signatureText turns an HTML signature into plain lines: breaks and blocks end a line, tags go, entities are read.
func signatureText(value string) string {
	value = strings.ReplaceAll(value, "\r", "")
	value = strings.ReplaceAll(value, "\n", " ")
	value = signatureBreaks.ReplaceAllString(value, "\n")
	value = html.UnescapeString(signatureTags.ReplaceAllString(value, ""))
	lines := strings.Split(value, "\n")
	for i, line := range lines {
		lines[i] = strings.Join(strings.Fields(line), " ")
	}
	return strings.TrimSpace(signatureBlank.ReplaceAllString(strings.Join(lines, "\n"), "\n\n"))
}
