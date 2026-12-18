package backend

import (
	"context"
	"errors"
	"log"
	"time"
)

// Progress events with a negative count describe a phase instead of a message count.
const importPreparing = -3

// importMailboxSize tells, during the first import, how many messages the whole mailbox at the provider holds.
const importMailboxSize = -6

const (
	importAuthorizing = iota
	importConnecting
	importListingFolders
	importReadingCache
	importCheckingInbox
	importCheckingArchive
	importCheckingSent
	importCheckingSpam
	importCheckingTrash
	importCheckingFolder
	importCheckingChanges
	importWaitingForBatch
)

func reportRecentImportReady(progress func(int, int)) {
	if progress != nil {
		progress(-2, 0)
	}
}

func (s *Store) markRecentImportReady(ctx context.Context, account string, cutoff time.Time) error {
	_, err := s.db.ExecContext(ctx, "INSERT OR REPLACE INTO metadata(key,value) VALUES(?,?)",
		recentImportKey+account, cutoff.Format(time.DateOnly))
	return err
}

// syncPage persists the cursor and import state with the messages before reporting progress.
func (s *Store) syncPage(ctx context.Context, account Account, progress func(int, int),
	receive func(context.Context, Account, string) (Batch, error)) (SyncResult, error) {
	cursor, err := s.Cursor(ctx, account.ID)
	if err != nil {
		return SyncResult{}, err
	}
	batch, err := receive(ctx, account, cursor)
	if err != nil {
		return SyncResult{}, err
	}
	result, err := s.CacheBatch(ctx, account.ID, batch)
	if err == nil {
		if batch.recentImportReady {
			reportRecentImportReady(progress)
		} else if progress != nil && batch.hasImportProgress {
			if batch.mailboxTotal > 0 {
				progress(importMailboxSize, batch.mailboxTotal)
			}
			progress(batch.progressSaved, batch.progressTotal)
		}
	}
	return result, err
}

type mailSyncAdapter interface {
	SyncAccount(context.Context, Account, func(int, int)) (SyncResult, error)
	WaitForMail(context.Context, Account) error
}

func (m *ManagedAccounts) SyncAccount(ctx context.Context, account Account, progress func(int, int)) (SyncResult, error) {
	if account.Provider == ManagedJMAP {
		return m.syncJMAP(ctx, account, progress)
	}
	if progress != nil && account.ImportPending && !account.RecentImportReady {
		progress(importPreparing, importAuthorizing)
	}
	transport, err := m.transport(ctx, account)
	if err != nil {
		return SyncResult{}, err
	}
	result, err := transport.SyncAccount(ctx, account, progress)
	if !transport.useGmailAPI && err == nil && !result.HasMore && account.ImportPending {
		_, err = m.store.db.ExecContext(ctx, "DELETE FROM metadata WHERE key=?", pendingImportKey+account.ID)
	}
	return result, err
}

func (m *ManagedAccounts) syncJMAP(ctx context.Context, account Account, progress func(int, int)) (SyncResult, error) {
	m.store.jmapSyncMu.Lock()
	defer m.store.jmapSyncMu.Unlock()
	return m.store.syncPage(ctx, account, progress, func(ctx context.Context, account Account, cursor string) (Batch, error) {
		box, err := m.fastmailMailbox(ctx, account)
		if err != nil {
			return Batch{}, err
		}
		return box.receivePage(ctx, cursor, account.ImportPending, progress)
	})
}

func (p *InternetProvider) SyncAccount(ctx context.Context, account Account, progress func(int, int)) (SyncResult, error) {
	if p.Email != account.Email {
		return SyncResult{}, ErrInvalid
	}
	if !p.useGmailAPI {
		return p.syncFolders(ctx, account, progress)
	}
	result, err := p.syncGmail(ctx, account, progress)
	if err != nil && ctx.Err() == nil {
		var status gmailHTTPError
		if errors.As(err, &status) {
			log.Printf("Gmail sync interrupted: HTTP %d", status)
		} else {
			log.Printf("Gmail sync interrupted: %T", err)
		}
	}
	return result, err
}

func (m *ManagedAccounts) WaitForMail(ctx context.Context, account Account) error {
	if account.Provider == ManagedJMAP {
		return waitForMailPoll(ctx)
	}
	transport, err := m.transport(ctx, account)
	if err != nil {
		return err
	}
	return transport.WaitForMail(ctx, account)
}

func (p *InternetProvider) WaitForMail(ctx context.Context, account Account) error {
	if p.Email != account.Email {
		return ErrInvalid
	}
	if p.useGmailAPI {
		return waitForMailPoll(ctx)
	}
	return p.waitInbox(ctx)
}

func waitForMailPoll(ctx context.Context) error {
	timer := time.NewTimer(18 * time.Second)
	defer timer.Stop()
	select {
	case <-timer.C:
		return nil
	case <-ctx.Done():
		return ctx.Err()
	}
}
