# gràmma architecture

[Quickshell](frontend/gramma.qml) and the [macOS preview](frontend/mac-preview/) host the shared Qt/QML workspace. The [Qt bridge](frontend/mailbox-engine/) talks HTTP over a private Unix socket to [grammad](backend/cmd/grammad/). The daemon owns durable data and [API handlers](backend/internal/api/). [WorkspaceSession](frontend/WorkspaceSession.qml) coordinates selection, navigation and queries, and [mail-store.js](frontend/mail-store.js) applies results to UI state.

- **Sync.** [Shared sync entry points](backend/internal/backend/mail_sync.go) route to Gmail API, JMAP for Fastmail OAuth, or password-based IMAP. Adapters own protocol details, including provider-side changes to read state, flags and folders.
- **Inbox.** Only connected accounts contribute to active views. Mail retained after disconnection stays in storage. Primary, Promotions, Social and Updates appear when every connected account in the Inbox scope advertises Gmail categories. Other scopes have no category filter.
- **Storage and search.** SQLite holds mail, drafts and outbox jobs. A separate blob store holds attachment and image bytes. A [background queue](backend/internal/backend/attachment_search.go) adds supported cached attachment text to SQLite FTS5. PDF extraction uses go-fast-pdf in a grammad subprocess. Results reflect local index coverage.
- **Reading.** Lists return summaries. [ThreadQuery](frontend/ThreadQuery.qml) requests the full selected message directly if the conversation fetch fails or omits it. [QuotedBody](backend/quotedbody/) identifies expandable quote history. The [litehtml reader](frontend/html-engine/) falls back to plain text if needed. grammad enforces remote-image policy before fetching.
- **Sending.** [DraftSync](frontend/DraftSync.qml) persists the [editor’s](frontend/editor-engine/) working copy. The [outbox](backend/internal/backend/outbox.go) supports undo before delivery and dispatches via JMAP or SMTP. An interrupted send can be marked uncertain if the provider may have accepted it.
- **Credentials.** Managed credentials live in macOS Keychain or Linux Secret Service. SQLite and the blob store hold unencrypted mail. Browser OAuth uses a separate callback flow.

[Frontend and cache guide](frontend/FRONTEND.md) · [Provider setup and daemon operation](backend/README.md) · [API examples](backend/API.md) · [Query contracts](tests/QUERY_TEST_COVERAGE.md)

The daemon’s `--seed` option loads synthetic mail with simulated delivery. Integration scripts use temporary sockets and profiles.
