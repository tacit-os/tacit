package backend

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"io"
	"net/http"
	"net/mail"
	"strings"
	"time"
)

const ManagedJMAP = "managed-jmap"

var ErrFastmailSignInAgain = errors.New("fastmail_sign_in_again")

const (
	fastmailIssuer     = "https://api.fastmail.com"
	fastmailOAuthScope = "urn:ietf:params:oauth:scope:mail offline_access"
)

type fastmailCredentials struct {
	ClientID     string `json:"client_id"`
	RefreshToken string `json:"refresh_token"`
}

func registerFastmail(ctx context.Context, redirect string) (string, error) {
	payload, err := json.Marshal(map[string]any{
		"client_name": "gràmma", "redirect_uris": []string{redirect},
		"token_endpoint_auth_method": "none", "scope": fastmailOAuthScope,
		"grant_types": []string{"authorization_code", "refresh_token"}, "response_types": []string{"code"},
	})
	if err != nil {
		return "", err
	}
	req, err := http.NewRequestWithContext(ctx, http.MethodPost, fastmailIssuer+"/oauth/register", bytes.NewReader(payload))
	if err != nil {
		return "", err
	}
	req.Header.Set("Content-Type", "application/json")
	res, err := googleHTTPClient().Do(req)
	if err != nil {
		return "", err
	}
	defer res.Body.Close()
	var registration struct {
		ClientID string `json:"client_id"`
	}
	if res.StatusCode != http.StatusCreated || json.NewDecoder(io.LimitReader(res.Body, 64<<10)).Decode(&registration) != nil || registration.ClientID == "" {
		return "", ErrGoogleOAuthFailed
	}
	return registration.ClientID, nil
}

func fastmailOAuth(clientID string) GoogleOAuth {
	return GoogleOAuth{ClientID: clientID, tokenURL: fastmailIssuer + "/oauth/refresh",
		issuer: fastmailIssuer, authorizeURL: fastmailIssuer + "/oauth/authorize", scope: fastmailOAuthScope, resource: fastmailSession}
}

func (m *ManagedAccounts) completeFastmail(ctx context.Context, open func(string) error) (Account, error) {
	config := fastmailOAuth("")
	config.register = registerFastmail
	tokens, err := config.Authorize(ctx, open)
	if err != nil {
		return Account{}, err
	}
	box, err := openJMAP(ctx, fastmailSession, tokens.AccessToken)
	if err != nil {
		return Account{}, err
	}
	identities, err := box.identities(ctx)
	if err != nil || len(identities) == 0 {
		return Account{}, ErrGoogleOAuthFailed
	}
	address := identities[0].Email
	for _, identity := range identities {
		if strings.EqualFold(identity.Email, box.client.Session.Username) {
			address = identity.Email
			break
		}
	}
	if parsed, err := mail.ParseAddress(address); err != nil || parsed.Address != address {
		return Account{}, ErrInvalid
	}
	account := Account{ID: "managed-jmap-" + strings.ToLower(address), Name: address, Email: address, Provider: ManagedJMAP}
	m.mu.Lock()
	defer m.mu.Unlock()
	previous, err := m.store.Account(ctx, account.ID)
	if err != nil && !errors.Is(err, ErrNotFound) {
		return Account{}, err
	}
	save, importPending, err := fastmailSignIn(previous, errors.Is(err, ErrNotFound))
	if err != nil {
		return Account{}, err
	}
	if ctx.Err() != nil {
		return Account{}, ctx.Err()
	}
	credentials := fastmailCredentials{ClientID: tokens.clientID, RefreshToken: tokens.RefreshToken}
	raw, err := json.Marshal(credentials)
	if err != nil {
		return Account{}, err
	}
	m.fastmailMu.Lock()
	err = m.secrets.Put(ctx, account.ID, raw)
	if err == nil {
		m.cacheFastmailToken(account.ID, tokens)
	}
	m.fastmailMu.Unlock()
	if err != nil {
		return Account{}, ErrCredentialStore
	}
	if save {
		account.ImportPending = importPending
		if err := m.store.saveManagedAccount(ctx, account); err != nil {
			cleanup, cancel := context.WithTimeout(context.WithoutCancel(ctx), 5*time.Second)
			defer cancel()
			_ = m.disconnectAccountCredential(cleanup, account.ID)
			return Account{}, err
		}
	}
	return account, nil
}

// fastmailSignIn says what signing in to a Fastmail account does to the one already here under its name: whether it
// is saved, and whether its import still has mail to fetch. An account still being cleared away comes back with what
// is left of it, and its import fetches the rest.
func fastmailSignIn(previous Account, newAccount bool) (save, importPending bool, err error) {
	switch previous.Provider {
	case stoppingIMAP:
		return false, false, ErrConflict
	case ManagedJMAP:
		return false, false, nil
	}
	return true, newAccount || previous.ImportPending || previous.Provider == removingIMAP, nil
}

func (m *ManagedAccounts) cacheFastmailToken(id string, token GoogleTokens) {
	if m.fastmailTokens == nil {
		m.fastmailTokens = make(map[string]cachedGoogleToken)
	}
	m.fastmailTokens[id] = cachedGoogleToken{access: token.AccessToken, refresh: token.RefreshToken,
		expires: time.Now().Add(time.Duration(token.ExpiresIn) * time.Second)}
}

func (m *ManagedAccounts) fastmailAccess(ctx context.Context, account Account) (string, error) {
	m.fastmailMu.Lock()
	defer m.fastmailMu.Unlock()
	if token := m.fastmailTokens[account.ID]; token.expires.After(time.Now().Add(time.Minute)) {
		return token.access, nil
	}
	raw, err := m.secrets.Get(ctx, account.ID)
	var credentials fastmailCredentials
	if err != nil || json.Unmarshal(raw, &credentials) != nil || credentials.ClientID == "" || credentials.RefreshToken == "" {
		return "", ErrCredentialStore
	}
	tokens, err := fastmailOAuth(credentials.ClientID).Refresh(ctx, credentials.RefreshToken)
	if errors.Is(err, ErrGoogleSignInAgain) {
		return "", ErrFastmailSignInAgain
	}
	if err != nil {
		return "", err
	}
	if tokens.RefreshToken != credentials.RefreshToken {
		credentials.RefreshToken = tokens.RefreshToken
		raw, err = json.Marshal(credentials)
		if err != nil {
			return "", err
		}
		if err := m.secrets.Put(ctx, account.ID, raw); err != nil {
			return "", ErrCredentialStore
		}
	}
	m.cacheFastmailToken(account.ID, tokens)
	return tokens.AccessToken, nil
}

func (m *ManagedAccounts) fastmailMailbox(ctx context.Context, account Account) (*jmapMailbox, error) {
	token, err := m.fastmailAccess(ctx, account)
	if err != nil {
		return nil, err
	}
	endpoint := m.jmapEndpoint
	if endpoint == "" {
		endpoint = fastmailSession
	}
	return openJMAP(ctx, endpoint, token)
}

func (m *ManagedAccounts) disconnectAccountCredential(ctx context.Context, id string) error {
	if !strings.HasPrefix(id, "managed-jmap-") {
		return m.disconnectCredential(ctx, id)
	}
	m.fastmailMu.Lock()
	defer m.fastmailMu.Unlock()
	delete(m.fastmailTokens, id)
	return m.secrets.Delete(ctx, id)
}
