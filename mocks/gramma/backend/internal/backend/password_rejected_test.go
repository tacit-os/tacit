package backend

import (
	"errors"
	"fmt"
	"io"
	"testing"

	"github.com/emersion/go-imap/v2"
)

// Only the server's refusal of the password asks for a new one; a broken connection or a server that is down for now
// is retried.
func TestPasswordRejectedOnlyForTheServersRefusal(t *testing.T) {
	for _, test := range []struct {
		name string
		err  error
		want bool
	}{
		{"refused", &imap.Error{Type: imap.StatusResponseTypeNo, Code: imap.ResponseCodeAuthenticationFailed, Text: "Invalid credentials"}, true},
		{"refused without a code", &imap.Error{Type: imap.StatusResponseTypeNo, Text: "LOGIN failed"}, true},
		{"refused, wrapped", fmt.Errorf("login: %w", &imap.Error{Type: imap.StatusResponseTypeNo}), true},
		{"unavailable for now", &imap.Error{Type: imap.StatusResponseTypeNo, Code: imap.ResponseCodeUnavailable}, false},
		{"bad command", &imap.Error{Type: imap.StatusResponseTypeBad, Text: "parse error"}, false},
		{"connection lost", io.ErrUnexpectedEOF, false},
		{"other", errors.New("dial tcp: i/o timeout"), false},
	} {
		if got := passwordRejected(test.err); got != test.want {
			t.Errorf("%s: passwordRejected = %v, want %v", test.name, got, test.want)
		}
	}
}
