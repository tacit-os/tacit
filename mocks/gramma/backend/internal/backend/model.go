package backend

import (
	"errors"
	"time"

	"tacit.local/quotedbody"
)

var ErrInvalid = errors.New("invalid input")
var ErrNotFound = errors.New("not found")
var ErrConflict = errors.New("conflict")

type Address struct {
	Name  string `json:"name,omitempty"`
	Email string `json:"email"`
}
type Attachment struct {
	Inline    bool   `json:"inline,omitempty"`
	ID        string `json:"id"`
	Filename  string `json:"filename"`
	MediaType string `json:"media_type"`
	Size      int    `json:"size"`
	Width     int    `json:"width,omitempty"`
	Height    int    `json:"height,omitempty"`
	// TextOffset places a picture of a plain-text mail in its text, in UTF-16 units before which it was sent.
	TextOffset int `json:"text_offset,omitempty"`
	// Data is only an in-process fixture/import convenience. JSON uses immutable IDs.
	Data []byte `json:"-"`
}

// HeaderField is one field of a mail's header as it arrived, with encoded words decoded and folded lines joined.
type HeaderField struct {
	Name  string `json:"name"`
	Value string `json:"value"`
}

// Unsubscribe holds the ways a mailing list offers to leave it: a one-click HTTPS address (RFC 8058) that grammad
// can call, an address to write to, or a page to open.
type Unsubscribe struct {
	List     string `json:"list"`
	URL      string `json:"url,omitempty"`
	Mail     string `json:"mail,omitempty"`
	OneClick bool   `json:"one_click,omitempty"`
}

// BodyParts is persisted derived data; the original bodies remain authoritative.
// Source identifies their bytes, so flag-only writes can reuse the split.
type BodyParts struct {
	Version int               `json:"version"`
	Source  string            `json:"source"`
	Text    []quotedbody.Part `json:"text,omitempty"`
	HTML    []quotedbody.Part `json:"html,omitempty"`
}
type Message struct {
	BodyParts           *BodyParts    `json:"body_parts,omitempty"`
	RemoteImagesAllowed bool          `json:"remote_images_allowed,omitempty"`
	RemoteImages        []RemoteImage `json:"remote_images,omitempty"`
	Important           bool          `json:"important,omitempty"`
	Importance          string        `json:"importance,omitempty"`
	GmailLabels         []string      `json:"gmail_labels,omitempty"`
	// Category and SentCopy are said to the UI by Present, from the provider's own marks; never stored.
	Category string `json:"category,omitempty"`
	SentCopy bool   `json:"sent_copy,omitempty"`
	GmailHistoryID      string        `json:"gmail_history_id,omitempty"`
	Automated           bool          `json:"automated,omitempty"`
	// ToSelf marks mail the sender also addressed to themselves: it arrives as well as being sent.
	ToSelf         bool         `json:"to_self,omitempty"`
	TrashOrigin    string       `json:"trash_origin,omitempty"`
	ID             string       `json:"id"`
	AccountID      string       `json:"account_id"`
	RemoteID       string       `json:"remote_id,omitempty"`
	ConversationID string       `json:"conversation_id"`
	MessageID      string       `json:"message_id,omitempty"`
	ReplySourceID  string       `json:"reply_source_id,omitempty"`
	InReplyTo      string       `json:"in_reply_to,omitempty"`
	References     []string     `json:"references,omitempty"`
	From           Address      `json:"from"`
	To             []Address    `json:"to"`
	Cc             []Address    `json:"cc,omitempty"`
	Bcc            []Address    `json:"bcc,omitempty"`
	Subject        string       `json:"subject"`
	BodyText       string       `json:"body_text"`
	BodyHTML       string       `json:"body_html,omitempty"`
	HasHTML        bool         `json:"has_html,omitempty"`
	Mailbox        string       `json:"mailbox"`
	Unread         bool         `json:"unread"`
	Flagged        bool         `json:"flagged"`
	Date           time.Time    `json:"date"`
	Attachments    []Attachment `json:"attachments"`
	// Unsubscribe is how the list that sent this mail takes people off it (List-Unsubscribe).
	Unsubscribe *Unsubscribe `json:"unsubscribe,omitempty"`
	// Invitation is the event the mail carries, read from its calendar part.
	Invitation *Invitation `json:"invitation,omitempty"`
	// Unsubscribed marks mail from a list someone left here; it is looked up when a conversation is read.
	Unsubscribed bool `json:"unsubscribed,omitempty"`
	// Headers are kept beside the message, not in it: lists and sync never read them.
	Headers []HeaderField `json:"-"`
}
type Account struct {
	// CategoryProvider names whose inbox categories the account's mail carries ("gmail"); internal, the UI reads
	// Categories.
	CategoryProvider string `json:"-"`
	// MessageCount is how many messages of the account are on this computer, in all its folders.
	MessageCount int `json:"message_count"`
	// What the account can do and where it stands, for the UI: filled in by describe when accounts are read, so the
	// UI never reads the provider. SignIn is how the person signs in again ("google", "fastmail", "password"); State is
	// "signed_out", "stopping" or "removing" while the account is not syncing; AtProvider says its mail lives at a
	// provider; ProviderSignature says the provider tells the signature set up there; Categories are the inbox
	// categories its mail is sorted into.
	SignIn            string      `json:"sign_in,omitempty"`
	State             string      `json:"state,omitempty"`
	AtProvider        bool        `json:"at_provider,omitempty"`
	ProviderSignature bool        `json:"provider_signature,omitempty"`
	Categories        []string    `json:"categories,omitempty"`
	SyncSnapshot      *SyncResult `json:"sync_snapshot,omitempty"`
	RecentImportReady bool        `json:"recent_import_ready,omitempty"`
	ImportPending     bool        `json:"import_pending,omitempty"`
	ID                string      `json:"id"`
	Name              string      `json:"name"`
	Email             string      `json:"email"`
	Provider          string      `json:"provider"`
}
type MessagePatch struct {
	Unread  *bool  `json:"unread,omitempty"`
	Flagged *bool  `json:"flagged,omitempty"`
	Mailbox string `json:"mailbox,omitempty"`
}
type Query struct {
	AccountID, Mailbox, Search string
	Limit, Offset              int
}
type Page struct {
	Messages []Message `json:"messages"`
	Total    int       `json:"total"`
	Limit    int       `json:"limit"`
	Offset   int       `json:"offset"`
}
type Batch struct {
	recentImportReady            bool
	importComplete               bool
	hasImportProgress            bool
	progressSaved, progressTotal int
	mailboxTotal                 int
	Removed                      []string
	Messages                     []Message
	Cursor                       string
	HasMore                      bool
}
type SyncResult struct {
	LastSynced        int64             `json:"last_synced,omitempty"`
	SyncedFolders     map[string]string `json:"synced_folders,omitempty"`
	SentCopyPending   bool              `json:"sent_copy_pending,omitempty"`
	NewUnread         int               `json:"new_unread,omitempty"`
	NewLikelyPersonal int               `json:"new_likely_personal,omitempty"`
	Received          int               `json:"received"`
	Cursor            string            `json:"cursor"`
	HasMore           bool              `json:"has_more"`
}
type Job struct {
	SentAt    string `json:"sent_at,omitempty"`
	UndoUntil int64  `json:"undo_until,omitempty"`
	ID        string  `json:"id"`
	MessageID string  `json:"message_id"`
	Key       string  `json:"idempotency_key"`
	State     string  `json:"state"`
	Attempts  int     `json:"attempts"`
	LastError string  `json:"last_error,omitempty"`
	// RetryAt is when mail that failed for want of a connection is tried again by itself, in Unix milliseconds.
	RetryAt int64   `json:"retry_at,omitempty"`
	Message Message `json:"-"`
	// Outgoing is what the Outbox shows of the message while it has not gone yet.
	Outgoing *OutgoingMessage `json:"message,omitempty"`
}

// OutgoingMessage is what the Outbox lists of a message waiting to be sent.
type OutgoingMessage struct {
	AccountID string   `json:"account_id"`
	Subject   string   `json:"subject"`
	To        []string `json:"to"`
	Preview   string   `json:"preview"`
}
type Receipt struct {
	RemoteID string
	SentAt   time.Time
}
