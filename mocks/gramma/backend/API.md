# gràmma mail API v1

Transport: HTTP/JSON over a Unix domain socket. No TCP port. Use `http://localhost` as the HTTP URL with your socket transport. JSON mutation bodies must be a single object with `Content-Type: application/json`; unknown fields are rejected. JSON requests are limited to 8 MiB. Attachment uploads use raw binary bodies instead, with a separate 256 MiB limit per file. Browser Origin headers are rejected.

## Routes

| Method | Path | Behaviour |
| --- | --- | --- |
| GET | `/v1/health` | Status and API version |
| GET | `/v1/accounts` | Accounts as an array; with `--seed` the synthetic `work` and `personal`. Besides `id`, `name`, `email`, each says what it can do: `sign_in` (`google`, `fastmail` or `password`: how the person signs in again), `state` (`signed_out`, `stopping` or `removing` while it does not sync), `at_provider` (its mail lives at a provider), `provider_signature` (the provider tells its signature), `categories` (the inbox categories its mail is sorted into) and `message_count` (how many of its messages are on this computer, drafts and the outbox aside). `provider` is the transport, for diagnostics; the UI does not read it |
| POST | `/v1/accounts/imap` | Connect an IMAP/SMTP account: `email`, `username`, `imap`, `smtp`, `password`; returns `{account}` or `{error}` |
| POST | `/v1/accounts/{id}/reconnect` | `password`; store a new password for a managed account; returns `{ok}` or `{error}` |
| GET | `/v1/accounts/{id}/signature` | `{signature}`: the signature set up at the provider (a Fastmail identity, over JMAP) as plain text; empty for every other account |
| GET | `/v1/accounts/{id}/disconnect` | `{drafts, waiting, uncertain}`: unsent work that disconnecting would affect |
| POST | `/v1/accounts/{id}/disconnect` | `remove_local_copy` (required); returns `{ok}`. A removed account and its mail are hidden at once; grammad clears the local copy away in the background, and after a restart goes on where it stopped |
| GET | `/v1/accounts/{id}/folders` | `{available, assigned, manual}`: provider folders and which one serves each mailbox |
| PUT | `/v1/accounts/{id}/folders` | `manual` (object, required); override the mapping, returns the new settings |
| GET | `/v1/accounts/{id}/address-suggestions` | `q`; known addresses for the recipient fields |
| POST | `/v1/oauth/{provider}` | Start a browser sign-in; returns the login (with its URL) or `{error}` |
| GET | `/v1/oauth/{provider}/{id}` | State of a browser sign-in |
| DELETE | `/v1/oauth/{provider}/{id}` | Cancel a browser sign-in; returns `{ok}` |
| GET | `/v1/mailboxes/counts` | Array of `{account_id, mailbox, unread, total}` |
| GET | `/v1/mailboxes/category-counts` | `[{account_id,category,unread,total}]` for each Gmail inbox category, counted as its list shows it |
| GET | `/v1/messages` | `account_id`, `mailbox`, `q`, `limit` (default 50, max 100), `offset`. `view=1` returns a list view instead, without HTML and with shortened bodies; it takes `search`, `snapshot`, `category` (`personal`, `promotions`, `social`, `updates` or `forums`), `filter`, `sort`, `generation`, `locale`, `selected_id` |
| GET | `/v1/messages/{id}` | Message with attachment metadata |
| PATCH | `/v1/messages/{id}` | Optional `unread`, `flagged`, `mailbox` |
| DELETE | `/v1/messages/{id}` | Delete a message in Trash for good; returns `{ok}` |
| POST | `/v1/messages/{id}/delete-trash-thread` | `ids`; delete those messages of the thread in Trash for good |
| POST | `/v1/messages/{id}/delete-spam-thread` | `ids`; delete those messages of the thread in Spam for good |
| POST | `/v1/messages/{id}/restore-trash-thread` | Move the thread's messages in Trash back; returns `{ok}` |
| POST | `/v1/messages/{id}/restore-trash` | Move this one message in Trash back to where it was; returns `{ok}` |
| GET | `/v1/conversations/{id}?account_id=work` | All messages in chronological order, with cached remote images resolved |
| POST | `/v1/conversations/{id}/trash` | `account_id`; move the conversation to Trash, returns `{undo_token}` |
| POST | `/v1/conversation-trash/{token}/undo` | `{}`; undo that move |
| GET / PUT | `/v1/settings/image-policy` | Default remote-image policy; PUT takes `policy`: `always`, `never` or `ask_first` |
| GET / PUT | `/v1/messages/{id}/image-policy` | Remote-image policy for the message's sender; PUT takes `policy`: `always` or `never` |
| POST | `/v1/messages/{id}/image-consent` | Allow this message's remote images once; returns `{ok}` |
| GET | `/v1/messages/{id}/headers` | `{headers: [{name, value}]}`: the header fields as the mail arrived, in order; mail without a kept header gets its main fields |
| POST | `/v1/messages/{id}/unsubscribe` | Leaves the list that sent the mail: one-click HTTPS (RFC 8058) or a mail to its address; returns `{done}`, or `{done: false, open}` with the page to open when the list offers nothing else |
| GET | `/v1/messages/{id}/remote-image?url=…` | Image bytes from the cache, fetched first if policy allows. `Cache-Control: only-if-cached` never fetches; an uncached image the policy blocks returns 504 |
| POST | `/v1/accounts/{account_id}/attachments?filename=report.pdf` | Raw binary upload; Content-Type identifies the file; returns metadata, 201 |
| GET / HEAD | `/v1/messages/{id}/attachments/{attachment_id}` | Stream original bytes; supports HTTP Range (206) |
| POST | `/v1/drafts` | Create draft; returns 201 |
| PUT | `/v1/drafts/{id}` | Replace draft; returns 200 |
| POST | `/v1/agent/draft-suggestion` | `account_id`, `source_id`, `instruction`, `subject`, `recipients`, `all_accounts`; returns `{draft}`, or `{error}` when the local model is unavailable |
| POST | `/v1/send` | `draft_id`, `idempotency_key`, optional `undo_seconds` (0–60); returns durable job, 202 |
| GET | `/v1/outbox` | Active and retryable jobs as `{jobs:[...]}`; each has `message` with `account_id`, `subject`, `to` and `preview` for the Outbox |
| GET | `/v1/outbox/{id}` | Job state, attempts and last error |
| POST | `/v1/outbox/{id}/undo` | `{}`; restore a message to Drafts: a queued one before its undo deadline, a `failed` or `uncertain` one at any time |
| POST | `/v1/outbox/{id}/retry` | `{}`; retry `failed` or `uncertain` job |
| POST | `/v1/sync` | `account_id`; receive one batch (up to 100 events). Returns `{sign_in_again}` when the provider needs a new sign-in (an expired Google or Fastmail sign-in, or a password the IMAP server refused; the account's `sign_in` says how); any other failure is an error to retry |
| POST | `/v1/sync/wait` | `account_id`; wait until the account's Inbox is ready, returns `{ready}` |
| POST | `/v1/sync/import` | `account_id`; first import, streamed as NDJSON: `{started}`, `{downloaded,total}`…, `{done,ok,result}` |
| POST | `/v1/mock/incoming` | `account_id`, `message`; append a mock remote event, 201 |
| POST | `/v1/mock/fail-next-send` | `account_id`; simulate one delivery failure |
| POST | `/v1/mock/flush` | `{}`; synchronously process queued sends |

The `/v1/oauth` routes and the account routes for connecting, reconnecting and disconnecting exist only when grammad manages provider accounts.

Errors: 400 invalid input, 404 unknown resource, 409 incompatible state/key reuse, 413 attachment too large, 415 wrong content type, 504 remote image not cached, 500 internal failure. The error body is plain text. Successful response bodies are JSON except attachment bytes. Lists return `{messages,total,limit,offset}`. Conversation and account responses are arrays. Repeated sync calls are needed while `has_more` is true.

Job states: `queued` → `sending` → `sent` or `failed`. Restart changes interrupted `sending` jobs to `uncertain`. A job that failed only because the server could not be reached carries `retry_at` (Unix ms) and is requeued by itself at that time, waiting longer each try up to five minutes; any other failed or uncertain job is requeued only by an explicit retry. “Sent” is mock delivery only.

`Message` uses snake_case fields. Core fields: `id`, `account_id`, `remote_id`, `conversation_id`, `from:{name,email}`, `to`, `cc`, `bcc`, `subject`, `body_text`, `body_html`, `mailbox`, `unread`, `flagged`, `date` (RFC3339), `attachments`. Derived for the UI from the provider's own marks: `flagged` and `important` include Gmail's star and importance, `category` is the inbox category, and `sent_copy` marks a copy of sent mail the provider filed in the Inbox; provider labels are not returned. Optional threading fields: `message_id`, `in_reply_to`, `references`. Attachment response fields: `id`, `filename`, `media_type`, `size`. IDs are opaque. Upload a file first, then use `attachments:[{"id":"RETURNED_ATTACHMENT_ID"}]` in a draft or mock incoming message. References must belong to the same account. Supplied metadata is resolved from the stored reference. For draft updates provide the whole draft with the IDs to retain; omitted attachments are detached. Inline `data` in JSON is rejected. Attachment references and their bytes are immutable, so replacing a file means uploading a new reference. From defaults to the account identity; sending as another identity is rejected. Empty draft bodies/recipients are allowed while editing, but sending requires a recipient.

Folder patches accept `Inbox`, `Archive`, `Trash`, `Spam`; queued drafts cannot be moved. Incoming events require a stable non-empty `remote_id` and valid sender. Their supplied local ID is ignored. Updates to an existing remote ID replace cached content while retaining local read/flag/folder state.

## Try it

Start a seeded daemon as shown in the [backend README](README.md), then set `socket` to the path it printed:

```sh
socket=/tmp/gramma-dev.REPLACE_ME/mail.sock
curl --unix-socket "$socket" http://localhost/v1/health
curl --unix-socket "$socket" 'http://localhost/v1/messages?account_id=work&q=palette'
curl --unix-socket "$socket" 'http://localhost/v1/conversations/review?account_id=work'
```

Receive an additional mock message (inject first, sync second):

```sh
curl --unix-socket "$socket" -H 'Content-Type: application/json' \
  -d '{"account_id":"work","message":{"remote_id":"demo-1","conversation_id":"demo-thread","from":{"name":"Alex","email":"alex@example.com"},"to":[{"email":"lorenz@tacit.example"}],"subject":"Hello from the mock provider","body_text":"Ready for a local reply.","unread":true}}' \
  http://localhost/v1/mock/incoming
curl --unix-socket "$socket" -H 'Content-Type: application/json' \
  -d '{"account_id":"work"}' http://localhost/v1/sync
```

Create a draft. Copy its returned `id` into the send request:

```sh
curl --unix-socket "$socket" -H 'Content-Type: application/json' \
  -d '{"account_id":"work","conversation_id":"demo-thread","to":[{"email":"alex@example.com"}],"subject":"Re: Hello","body_text":"The local backend works."}' \
  http://localhost/v1/drafts
curl --unix-socket "$socket" -H 'Content-Type: application/json' \
  -d '{"draft_id":"REPLACE_WITH_DRAFT_ID","idempotency_key":"demo-send-1"}' \
  http://localhost/v1/send
```

Poll `/v1/outbox/REPLACE_WITH_JOB_ID`. With the default worker it becomes `sent` shortly. With `--worker-interval=0`, call `/v1/mock/flush` with `{}`. To demonstrate failure, arm `/v1/mock/fail-next-send` before queueing, then inspect the failed job and explicitly retry it.

## Attach a file without Base64

```sh
curl --unix-socket "$socket" \
  -H 'Content-Type: application/pdf' \
  --data-binary @report.pdf \
  'http://localhost/v1/accounts/work/attachments?filename=report.pdf'
```

Use the returned attachment ID when creating or updating a draft:

```sh
curl --unix-socket "$socket" -H 'Content-Type: application/json' \
  -d '{"account_id":"work","to":[{"email":"alex@example.com"}],"subject":"Report","body_text":"Attached.","attachments":[{"id":"REPLACE_WITH_ATTACHMENT_ID"}]}' \
  http://localhost/v1/drafts
```

Download through the message to which it is attached:

```sh
curl --unix-socket "$socket" \
  'http://localhost/v1/messages/REPLACE_WITH_MESSAGE_ID/attachments/REPLACE_WITH_ATTACHMENT_ID' \
  -o report-copy.pdf
curl --unix-socket "$socket" -H 'Range: bytes=0-1023' \
  'http://localhost/v1/messages/REPLACE_WITH_MESSAGE_ID/attachments/REPLACE_WITH_ATTACHMENT_ID'
```

Percent-encode filenames in the upload URL. Directory paths, control characters and filenames longer than 255 bytes are rejected. Empty files are supported. There is no automatic preview generation yet.


Received message JSON may include `body_parts`: `{version, source, text?, html?}`.
`source` is the hash of the authoritative original bodies. `text` and `html` are
ordered `{kind, content}` spans; `kind` is `content` or `quotedHistory`. Joining
all spans reconstructs the original body exactly. They are derived on storage,
not on reads. Compact list previews omit this field. Drafts and the send queue
continue to use the full original bodies. Missing parts mean display the original
body unchanged; no existing-cache backfill is required.
