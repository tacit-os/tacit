package backend

import (
	"context"
	"database/sql"
	"encoding/json"
	"errors"
	"net"
	"slices"
	"strings"
	"time"
)

func job(ctx context.Context, q interface {
	QueryRowContext(context.Context, string, ...any) *sql.Row
}, where string, arg string) (Job, error) {
	var j Job
	var b []byte
	e := q.QueryRowContext(ctx, `SELECT id,message_id,idempotency_key,state,attempts,last_error,payload,undo_until,
		COALESCE((SELECT retry_at FROM outbox_retries WHERE job_id=outbox.id),0),
		CASE WHEN state='sent' THEN (SELECT date FROM messages WHERE id=outbox.message_id) ELSE '' END FROM outbox WHERE `+where+`=?`, arg).Scan(&j.ID, &j.MessageID, &j.Key, &j.State, &j.Attempts, &j.LastError, &b, &j.UndoUntil, &j.RetryAt, &j.SentAt)
	if e != nil {
		return j, mapped(e)
	}
	if e = json.Unmarshal(b, &j.Message); e == nil && j.State != "sent" && j.State != "cancelled" {
		j.Outgoing = outgoing(j.Message)
	}
	return j, e
}

func outgoing(m Message) *OutgoingMessage {
	out := &OutgoingMessage{AccountID: m.AccountID, Subject: m.Subject, To: []string{}}
	for _, address := range slices.Concat(m.To, m.Cc, m.Bcc) {
		out.To = append(out.To, address.Email)
	}
	preview := []rune(strings.Join(strings.Fields(m.BodyText), " "))
	out.Preview = string(preview[:min(len(preview), 200)])
	return out
}
func (s *Store) Job(ctx context.Context, id string) (Job, error) { return job(ctx, s.db, "id", id) }

// ActiveJobs includes retryable jobs so the client can recover their status after a restart.
func (s *Store) ActiveJobs(ctx context.Context) ([]Job, error) {
	rows, err := s.db.QueryContext(ctx, `SELECT id,message_id,idempotency_key,state,attempts,last_error,undo_until,
		COALESCE((SELECT retry_at FROM outbox_retries WHERE job_id=outbox.id),0),payload FROM outbox WHERE state NOT IN ('sent','cancelled') ORDER BY rowid`)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	jobs := []Job{}
	for rows.Next() {
		var job Job
		var payload []byte
		if err := rows.Scan(&job.ID, &job.MessageID, &job.Key, &job.State, &job.Attempts, &job.LastError, &job.UndoUntil, &job.RetryAt, &payload); err != nil {
			return nil, err
		}
		var message Message
		if err := json.Unmarshal(payload, &message); err != nil {
			return nil, err
		}
		job.Outgoing = outgoing(message)
		jobs = append(jobs, job)
	}
	return jobs, rows.Err()
}

func (s *Store) Queue(ctx context.Context, draft, key string) (Job, error) {
	return s.QueueDelayed(ctx, draft, key, 0)
}

func (s *Store) QueueDelayed(ctx context.Context, draft, key string, seconds int) (Job, error) {
	if seconds < 0 || seconds > 60 {
		return Job{}, ErrInvalid
	}
	var until time.Time
	if seconds > 0 {
		until = time.Now().Add(time.Duration(seconds) * time.Second)
	}
	return s.queue(ctx, draft, key, until)
}

func (s *Store) queue(ctx context.Context, draft, key string, until time.Time) (Job, error) {
	if strings.TrimSpace(key) == "" || len(key) > 200 {
		return Job{}, ErrInvalid
	}
	tx, e := s.db.BeginTx(ctx, nil)
	if e != nil {
		return Job{}, e
	}
	defer tx.Rollback()
	existing, e := job(ctx, tx, "idempotency_key", key)
	if e == nil {
		if existing.MessageID != draft {
			return Job{}, ErrConflict
		}
		return existing, nil
	}
	if e != ErrNotFound {
		return Job{}, e
	}
	m, e := read(ctx, tx, draft)
	if e != nil {
		return Job{}, e
	}
	var provider string
	if e := tx.QueryRowContext(ctx, "SELECT provider FROM accounts WHERE id=?", m.AccountID).Scan(&provider); e != nil {
		return Job{}, mapped(e)
	}
	if provider == OfflineIMAP || provider == stoppingIMAP || provider == removingIMAP {
		return Job{}, ErrConflict
	}
	if m.Mailbox != "Drafts" {
		return Job{}, ErrConflict
	}
	if len(m.To)+len(m.Cc)+len(m.Bcc) == 0 || validate(m) != nil {
		return Job{}, ErrInvalid
	}
	if m.MessageID == "" {
		m.MessageID = "<" + id() + "@" + strings.SplitN(m.From.Email, "@", 2)[1] + ">"
	}
	j := Job{ID: id(), MessageID: m.ID, Key: key, State: "queued", Message: m}
	if !until.IsZero() {
		j.UndoUntil = until.UnixMilli()
	}
	b, e := json.Marshal(m)
	if e != nil {
		return j, e
	}
	_, e = tx.ExecContext(ctx, `INSERT INTO outbox(id,message_id,idempotency_key,state,payload,undo_until) VALUES(?,?,?,?,?,?)`, j.ID, m.ID, key, j.State, b, j.UndoUntil)
	if e != nil {
		return j, e
	}
	m.Mailbox = "Outbox"
	if e = s.write(ctx, tx, m); e != nil {
		return j, e
	}
	return j, tx.Commit()
}
func (s *Store) Claim(ctx context.Context) (Job, error) {
	tx, e := s.db.BeginTx(ctx, nil)
	if e != nil {
		return Job{}, e
	}
	defer tx.Rollback()
	var next string
	if e = tx.QueryRowContext(ctx, `SELECT id FROM outbox WHERE state='queued' AND undo_until<=? ORDER BY rowid LIMIT 1`, time.Now().UnixMilli()).Scan(&next); e != nil {
		return Job{}, mapped(e)
	}
	if _, e = tx.ExecContext(ctx, `UPDATE outbox SET state='sending',attempts=attempts+1 WHERE id=?`, next); e != nil {
		return Job{}, e
	}
	j, e := job(ctx, tx, "id", next)
	if e != nil {
		return j, e
	}
	return j, tx.Commit()
}
func (s *Store) finish(ctx context.Context, j Job, r Receipt, sendErr error) error {
	tx, e := s.db.BeginTx(ctx, nil)
	if e != nil {
		return e
	}
	defer tx.Rollback()
	state, last := "sent", ""
	var retryAt int64
	if sendErr != nil {
		state = "failed"
		if errors.Is(sendErr, ErrDeliveryUncertain) {
			state = "uncertain"
		} else if offline(sendErr) {
			retryAt = time.Now().Add(offlineRetryWait(j.Attempts)).UnixMilli()
		}
		last = sendErr.Error()
	} else {
		m, e := read(ctx, tx, j.MessageID)
		if e != nil {
			return e
		}
		// A sync may have observed the JMAP Sent copy before the send
		// worker committed its receipt. Keep the original local row.
		if strings.HasPrefix(r.RemoteID, jmapRemotePrefix) {
			var duplicate string
			err := tx.QueryRowContext(ctx, "SELECT id FROM messages WHERE account_id=? AND remote_id=? AND id<>?",
				m.AccountID, r.RemoteID, m.ID).Scan(&duplicate)
			if err == nil {
				if err := deleteMessage(ctx, tx, duplicate); err != nil {
					return err
				}
			} else if !errors.Is(err, sql.ErrNoRows) {
				return err
			}
		}
		m = formatForward(m)
		m.Mailbox = "Sent"
		m.RemoteID = r.RemoteID
		m.Date = r.SentAt
		m.Unread = false
		if e = s.write(ctx, tx, m); e != nil {
			return e
		}
	}
	result, e := tx.ExecContext(ctx, `UPDATE outbox SET state=?,last_error=? WHERE id=? AND state='sending'`, state, last, j.ID)
	if e != nil {
		return e
	}
	if n, e := result.RowsAffected(); e != nil {
		return e
	} else if n > 0 && retryAt > 0 {
		_, e = tx.ExecContext(ctx, `INSERT OR REPLACE INTO outbox_retries(job_id,retry_at) VALUES(?,?)`, j.ID, retryAt)
	} else if n > 0 {
		_, e = tx.ExecContext(ctx, `DELETE FROM outbox_retries WHERE job_id=?`, j.ID)
	}
	if e != nil {
		return e
	}
	return tx.Commit()
}
func (s *Store) Retry(ctx context.Context, id string) error {
	if _, e := s.db.ExecContext(ctx, `DELETE FROM outbox_retries WHERE job_id=?
		AND EXISTS (SELECT 1 FROM outbox WHERE id=? AND state='failed')`, id, id); e != nil {
		return e
	}
	r, e := s.db.ExecContext(ctx, `UPDATE outbox SET state='queued',last_error='' WHERE id=? AND state IN ('failed','uncertain')
        AND EXISTS (SELECT 1 FROM messages m JOIN accounts a ON a.id=m.account_id
        WHERE m.id=outbox.message_id AND a.provider NOT IN (?,?,?))`, id, OfflineIMAP, stoppingIMAP, removingIMAP)
	if e != nil {
		return e
	}
	n, e := r.RowsAffected()
	if e != nil {
		return e
	}
	if n == 0 {
		if _, e = s.Job(ctx, id); e != nil {
			return e
		}
		return ErrConflict
	}
	return nil
}

// offline says whether mail could not go only because there was no connection: the server was never reached, so it
// surely has not gone and can be tried again by itself. A refusal, or a send cut off midway, waits for the person.
func offline(err error) bool {
	if errors.Is(err, ErrDeliveryUncertain) {
		return false
	}
	var network net.Error
	return errors.As(err, &network)
}

// offlineRetryWait is how long mail waits for a connection before it is tried again: a quarter of a minute at first,
// then twice as long each time, five minutes at most.
func offlineRetryWait(attempts int) time.Duration {
	return min(15*time.Second<<min(max(attempts-1, 0), 5), 5*time.Minute)
}

// retryOffline puts mail that waited long enough for a connection back in line to be sent.
func (s *Store) retryOffline(ctx context.Context) error {
	tx, e := s.db.BeginTx(ctx, nil)
	if e != nil {
		return e
	}
	defer tx.Rollback()
	now := time.Now().UnixMilli()
	if _, e = tx.ExecContext(ctx, `UPDATE outbox SET state='queued' WHERE state='failed'
		AND id IN (SELECT job_id FROM outbox_retries WHERE retry_at<=?)
		AND EXISTS (SELECT 1 FROM messages m JOIN accounts a ON a.id=m.account_id
		WHERE m.id=outbox.message_id AND a.provider NOT IN (?,?,?))`, now, OfflineIMAP, stoppingIMAP, removingIMAP); e != nil {
		return e
	}
	if _, e = tx.ExecContext(ctx, `DELETE FROM outbox_retries WHERE retry_at<=?
		AND job_id IN (SELECT id FROM outbox WHERE state='queued')`, now); e != nil {
		return e
	}
	return tx.Commit()
}

// Recover must run only after this process has acquired the exclusive socket.
func (s *Store) Recover(ctx context.Context) error {
	_, e := s.db.ExecContext(ctx, `UPDATE outbox SET state='uncertain',last_error='Delivery outcome unknown after interruption; explicit retry required' WHERE state='sending'`)
	return e
}

func (s *Store) UndoSend(ctx context.Context, id string) error {
	tx, err := s.db.BeginTx(ctx, nil)
	if err != nil {
		return err
	}
	defer tx.Rollback()
	j, err := job(ctx, tx, "id", id)
	if err != nil {
		return err
	}
	if j.State == "cancelled" {
		return nil
	}
	// Mail that did not go, or may not have, can be taken back to Drafts and changed.
	if j.State != "failed" && j.State != "uncertain" && (j.State != "queued" || j.UndoUntil <= time.Now().UnixMilli()) {
		return ErrConflict
	}
	if err = s.write(ctx, tx, j.Message); err != nil {
		return err
	}
	if _, err = tx.ExecContext(ctx, "UPDATE outbox SET state='cancelled' WHERE id=?", id); err != nil {
		return err
	}
	return tx.Commit()
}
