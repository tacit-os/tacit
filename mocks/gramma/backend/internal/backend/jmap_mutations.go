package backend

import (
	"context"
	"fmt"
	"strings"

	jmap "git.sr.ht/~rockorager/go-jmap"
	"git.sr.ht/~rockorager/go-jmap/mail/email"
	"git.sr.ht/~rockorager/go-jmap/mail/mailbox"
)

func (m *jmapMailbox) patchMessages(ctx context.Context, messages []Message, patch MessagePatch) error {
	changes := jmap.Patch{}
	if patch.Unread != nil {
		changes["keywords/$seen"] = nil
		if !*patch.Unread {
			changes["keywords/$seen"] = true
		}
	}
	if patch.Flagged != nil {
		changes["keywords/$flagged"] = nil
		if *patch.Flagged {
			changes["keywords/$flagged"] = true
		}
	}
	if patch.Mailbox != "" {
		role := map[string]mailbox.Role{"Inbox": mailbox.RoleInbox, "Archive": mailbox.RoleArchive,
			"Sent": mailbox.RoleSent, "Spam": mailbox.RoleJunk, "Trash": mailbox.RoleTrash}[patch.Mailbox]
		if role == "" {
			return ErrConflict
		}
		folders, err := m.folders(ctx)
		if err != nil {
			return err
		}
		if folders[role] == "" {
			return fmt.Errorf("JMAP server has no %s mailbox", patch.Mailbox)
		}
		changes["mailboxIds"] = map[jmap.ID]bool{folders[role]: true}
	}
	update := make(map[jmap.ID]jmap.Patch)
	for _, message := range messages {
		if id, ok := strings.CutPrefix(message.RemoteID, jmapRemotePrefix); ok {
			update[jmap.ID(id)] = changes
		}
	}
	if len(update) == 0 {
		return nil
	}
	result, err := jmapCall[*email.SetResponse](ctx, m, &email.Set{Account: m.account, Update: update})
	if err != nil {
		return err
	}
	for id := range update {
		if _, ok := result.Updated[id]; !ok {
			return fmt.Errorf("JMAP server refused one or more message updates")
		}
	}
	return nil
}
