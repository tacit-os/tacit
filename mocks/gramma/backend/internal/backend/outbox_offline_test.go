package backend

import (
	"errors"
	"fmt"
	"net"
	"net/textproto"
	"testing"
	"time"
)

// Only mail that never reached the server is tried again by itself: a refusal, or a send cut off midway, waits for the
// person, so nothing goes twice.
func TestOnlyMailThatNeverReachedTheServerIsTriedAgainByItself(t *testing.T) {
	unreachable := &net.OpError{Op: "dial", Net: "tcp", Err: errors.New("network is unreachable")}
	for _, c := range []struct {
		err  error
		want bool
	}{
		{unreachable, true},
		{&net.DNSError{Err: "no such host", Name: "smtp.example.test"}, true},
		{fmt.Errorf("%w: %w", ErrGoogleOAuthFailed, unreachable), true},
		{fmt.Errorf("%w: %v", ErrDeliveryUncertain, unreachable), false},
		{fmt.Errorf("%w: %w", ErrDeliveryUncertain, unreachable), false},
		{&textproto.Error{Code: 550, Msg: "mailbox unavailable"}, false},
		{ErrGoogleSignInAgain, false},
	} {
		if got := offline(c.err); got != c.want {
			t.Errorf("%v: tried again by itself %v, want %v", c.err, got, c.want)
		}
	}
	if offlineRetryWait(1) != 15*time.Second || offlineRetryWait(2) != 30*time.Second || offlineRetryWait(20) != 5*time.Minute {
		t.Fatalf("waits: %s %s %s", offlineRetryWait(1), offlineRetryWait(2), offlineRetryWait(20))
	}

	s, _, svc := openTest(t)
	d := draft(t, s, "Offline")
	queued, err := svc.SendDraft(ctx, d.ID, "offline-key")
	if err != nil {
		t.Fatal(err)
	}
	claimed, err := s.Claim(ctx)
	if err != nil || claimed.ID != queued.ID {
		t.Fatalf("claim: %+v, %v", claimed, err)
	}
	if err := s.finish(ctx, claimed, Receipt{}, unreachable); err != nil {
		t.Fatal(err)
	}
	waiting, err := s.Job(ctx, queued.ID)
	if err != nil || waiting.State != "failed" || waiting.RetryAt <= time.Now().UnixMilli() {
		t.Fatalf("waiting for a connection: %+v, %v", waiting, err)
	}
	// Before its time it stays; once its time has come, the next round sends it.
	if _, err := svc.Flush(ctx); err != nil {
		t.Fatal(err)
	}
	if still, _ := s.Job(ctx, queued.ID); still.State != "failed" {
		t.Fatalf("tried again too early: %+v", still)
	}
	if _, err := s.db.ExecContext(ctx, "UPDATE outbox_retries SET retry_at=? WHERE job_id=?", time.Now().Add(-time.Second).UnixMilli(), queued.ID); err != nil {
		t.Fatal(err)
	}
	if _, err := svc.Flush(ctx); err != nil {
		t.Fatal(err)
	}
	if sent, _ := s.Job(ctx, queued.ID); sent.State != "sent" || sent.RetryAt != 0 {
		t.Fatalf("not sent once the connection was back: %+v", sent)
	}
}
