package backend

import (
	"context"
	"errors"
	"io"
	"net/http"
	"net/http/httptest"
	"net/url"
	"testing"
)

func TestFastmailOAuthUsesRegisteredLoopbackAndJMAPResource(t *testing.T) {
	var registered string
	tokenServer := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if err := r.ParseForm(); err != nil || r.PostForm.Get("client_id") != "native-client" ||
			r.PostForm.Get("resource") != fastmailSession || r.PostForm.Get("redirect_uri") != registered ||
			r.PostForm.Get("code") != "fastmail-code" || r.PostForm.Get("code_verifier") == "" {
			t.Error("incorrect JMAP token exchange")
			w.WriteHeader(http.StatusBadRequest)
			return
		}
		_, _ = io.WriteString(w, `{"access_token":"access","refresh_token":"refresh","expires_in":3600}`)
	}))
	defer tokenServer.Close()

	oauth := fastmailOAuth("")
	oauth.tokenURL = tokenServer.URL
	oauth.register = func(_ context.Context, redirect string) (string, error) {
		registered = redirect
		return "native-client", nil
	}
	tokens, err := oauth.Authorize(context.Background(), func(address string) error {
		u, err := url.Parse(address)
		if err != nil {
			return err
		}
		q := u.Query()
		if u.Host != "api.fastmail.com" || q.Get("resource") != fastmailSession ||
			q.Get("redirect_uri") != registered || q.Get("scope") != fastmailOAuthScope ||
			q.Get("code_challenge_method") != "S256" || q.Get("access_type") != "" {
			t.Error("incorrect Fastmail browser authorization")
		}
		callback := url.Values{"iss": {fastmailIssuer}, "state": {q.Get("state")}, "code": {"fastmail-code"}}
		result, err := http.Get(registered + "?" + callback.Encode())
		if err == nil {
			defer result.Body.Close()
			if result.StatusCode != http.StatusOK {
				t.Errorf("Fastmail callback status = %d", result.StatusCode)
			}
		}
		return err
	})
	if err != nil || tokens.clientID != "native-client" || tokens.RefreshToken != "refresh" {
		t.Fatalf("Fastmail authorization failed: %v", err)
	}
}

// Signing in again to a Fastmail account still being cleared away brings it back; one being stopped is still busy.
func TestSigningInToFastmailAgainKeepsWhatIsLeft(t *testing.T) {
	for _, c := range []struct {
		previous      Account
		newAccount    bool
		save, pending bool
		err           error
	}{
		{Account{}, true, true, true, nil},
		{Account{Provider: OfflineIMAP}, false, true, false, nil},
		{Account{Provider: OfflineIMAP, ImportPending: true}, false, true, true, nil},
		{Account{Provider: removingIMAP}, false, true, true, nil},
		{Account{Provider: ManagedJMAP}, false, false, false, nil},
		{Account{Provider: stoppingIMAP}, false, false, false, ErrConflict},
	} {
		save, pending, err := fastmailSignIn(c.previous, c.newAccount)
		if save != c.save || pending != c.pending || !errors.Is(err, c.err) {
			t.Errorf("%q: save %v, import pending %v, %v; want %v, %v, %v", c.previous.Provider, save, pending, err, c.save, c.pending, c.err)
		}
	}
}
