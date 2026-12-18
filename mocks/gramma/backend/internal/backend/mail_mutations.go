package backend

import (
	"context"
	"database/sql"
	"strings"
)

// Remote adapters translate the same message attributes and folder roles to
// their protocol, and may update provider metadata on the supplied messages.
type mailMutator interface {
	OwnsRemoteMessage(Account, string) bool
	PatchRemote(context.Context, Account, []Message, MessagePatch, map[string]string) error
}

func (s *Store) mutateRemote(ctx context.Context, tx *sql.Tx, messages []Message, patch MessagePatch) error {
	if patch.Mailbox == "" && patch.Unread == nil && patch.Flagged == nil {
		return nil
	}
	for _, message := range messages {
		if message.RemoteID == "" {
			continue
		}
		var account Account
		if err := tx.QueryRowContext(ctx, "SELECT id,email,provider FROM accounts WHERE id=?", message.AccountID).
			Scan(&account.ID, &account.Email, &account.Provider); err != nil {
			return mapped(err)
		}
		switch account.Provider {
		case OfflineIMAP, stoppingIMAP, removingIMAP:
			if remoteMail(message.RemoteID) {
				return ErrConflict
			}
			continue
		}
		transport, ok := s.remoteTransports[account.Provider].(mailMutator)
		if !ok {
			if remoteMail(message.RemoteID) && (account.Provider == ManagedIMAP || account.Provider == ManagedJMAP || account.Provider == "imap-smtp") {
				return ErrCredentialStore
			}
			continue
		}
		if !transport.OwnsRemoteMessage(account, message.RemoteID) {
			continue
		}
		folders, err := loadIMAPFolderSettings(ctx, tx, account.ID)
		if err != nil {
			return err
		}
		return transport.PatchRemote(ctx, account, messages, patch, folders)
	}
	return nil
}

func (s *Store) moveRemote(ctx context.Context, tx *sql.Tx, messages []Message, destination string) error {
	return s.mutateRemote(ctx, tx, messages, MessagePatch{Mailbox: destination})
}

func (m *ManagedAccounts) OwnsRemoteMessage(account Account, remoteID string) bool {
	if account.Provider == ManagedJMAP {
		return strings.HasPrefix(remoteID, jmapRemotePrefix)
	}
	return ownsInternetMessage(remoteID)
}

func (p *InternetProvider) OwnsRemoteMessage(_ Account, remoteID string) bool {
	return ownsInternetMessage(remoteID)
}

func ownsInternetMessage(remoteID string) bool {
	return strings.HasPrefix(remoteID, "imap:") || strings.HasPrefix(remoteID, gmailRemotePrefix)
}

func (m *ManagedAccounts) PatchRemote(ctx context.Context, account Account, messages []Message, patch MessagePatch, folders map[string]string) error {
	if account.Provider == ManagedJMAP {
		box, err := m.fastmailMailbox(ctx, account)
		if err != nil {
			return err
		}
		return box.patchMessages(ctx, messages, patch)
	}
	transport, err := m.transport(ctx, account)
	if err != nil {
		return err
	}
	return transport.PatchRemote(ctx, account, messages, patch, folders)
}

func (p *InternetProvider) PatchRemote(ctx context.Context, account Account, messages []Message, patch MessagePatch, folders map[string]string) error {
	if p.Email != account.Email {
		return ErrCredentialStore
	}
	transport := *p
	transport.folderOverrides = folders
	if patch.Mailbox != "" {
		if err := transport.moveTrash(ctx, messages, patch.Mailbox); err != nil {
			return err
		}
	}
	if patch.Unread == nil && patch.Flagged == nil {
		return nil
	}
	for i := range messages {
		message := &messages[i]
		switch {
		case strings.HasPrefix(message.RemoteID, gmailRemotePrefix):
			prior := message.Mailbox
			if err := transport.gmail().patchFlags(ctx, message, patch); err != nil {
				return err
			}
			message.Mailbox = prior
		case strings.HasPrefix(message.RemoteID, "imap:"):
			if err := transport.patchFlags(ctx, message.RemoteID, patch); err != nil {
				return err
			}
		}
	}
	return nil
}

func (s *Store) restoreRemote(ctx context.Context, tx *sql.Tx, messages []Message, destination func(Message) string) error {
	for _, target := range []string{"Inbox", "Archive", "Sent", "Spam"} {
		var batch []Message
		var indexes []int
		for i, message := range messages {
			if destination(message) == target {
				batch = append(batch, message)
				indexes = append(indexes, i)
			}
		}
		if err := s.moveRemote(ctx, tx, batch, target); err != nil {
			return err
		}
		for i, index := range indexes {
			messages[index] = batch[i]
		}
	}
	return nil
}
