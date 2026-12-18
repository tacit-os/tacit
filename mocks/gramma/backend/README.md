# gràmma backend

`grammad` is the local Go daemon used by the gràmma frontend. It connects to mail providers, stores mail and drafts in a SQLite cache, and exposes a versioned HTTP/JSON API over a private Unix socket. The API has no TCP listener. Google sign-in uses a temporary loopback callback for the OAuth redirect.

## Run locally

Requires Go 1.27.4 or newer (see `go.mod`). Managed accounts use macOS Keychain (build with cgo enabled) or the Linux Secret Service via `secret-tool`.

From this directory:

```sh
go build -o bin/grammad ./cmd/grammad
dev_dir=$(mktemp -d /tmp/gramma-dev.XXXXXX)
./bin/grammad --seed --data-dir "$dev_dir/data" --socket "$dev_dir/mail.sock"
```

Use the printed socket path with `curl --unix-socket PATH http://localhost/v1/health`. Stop the daemon with Ctrl+C. Reuse the data directory to retain the cache. `--seed` loads demo accounts and mail with simulated delivery. Omit it to start an empty profile and connect a real account. `--worker-interval=0` disables automatic outbox polling for deterministic tests.

The standalone daemon defaults to `~/Library/Application Support/tacit/gramma-mock/mail.sqlite` on macOS and `$XDG_DATA_HOME/tacit/gramma-mock/mail.sqlite` on Linux (fallback `~/.local/share`). The socket is `gramma-mock/mail.sock` under `$XDG_RUNTIME_DIR` or the platform user cache directory. Its parent must be private. The daemon locks the socket path and replaces a stale socket only after the connection is refused. Use one daemon per data directory.

The [macOS preview launcher](../frontend/mac-preview/run.sh) builds and runs both the daemon and frontend. It uses `~/Library/Application Support/tacit/gramma-accounts/mail.sqlite` and `gramma-accounts/mail.sock` under `$XDG_RUNTIME_DIR` or `~/Library/Caches`.

## Provider support

Google and Fastmail offer browser-based OAuth sign-in. Choose a provider to prefill its IMAP and SMTP endpoints, or use **Another provider** to enter your own settings. Prefilled endpoints remain editable. Presets use the same password-based transport covered by local integration tests. Availability depends on the provider and account settings, and the tests do not sign in to each provider.

| Provider | Authentication | Register an app? | Support in gràmma |
| --- | --- | --- | --- |
| Gmail | OAuth 2.0 | Yes | **Integrated** via Google sign-in, Gmail API sync and SMTP with OAuth |
| Outlook / Hotmail | OAuth 2.0 | Yes | **Out of scope**. No Microsoft OAuth integration is planned |
| Microsoft 365 | OAuth 2.0 | Yes | **Out of scope**. No Microsoft OAuth integration is planned |
| Yahoo | OAuth 2.0 or app password | For OAuth | **Setup preset**, with an app password. Yahoo OAuth is unimplemented |
| AOL | OAuth 2.0 or app password | For OAuth | **Setup preset**, with an app password. AOL OAuth is unimplemented |
| iCloud | App password | No | **Setup preset**, with an app-specific password |
| GMX | Password or app password | No | **Setup preset** |
| WEB.DE | Password or app password | No | **Setup preset** |
| Fastmail | OAuth 2.0 over JMAP or app password over IMAP/SMTP | Automatic for native OAuth | **Integrated** via Fastmail sign-in, with a manual app-password fallback |
| Posteo | Password | No | **Setup preset** |
| mailbox.org | Password or app password | No | **Setup preset** |
| Proton Mail | Proton Mail Bridge | No | **Bridge setup preset**, with SSL and a system-trusted Bridge certificate. Live connection unverified |
| Own mail server | Server-dependent | No for password-based setup | **Manual**, if the server meets the requirements below |

The manual connection uses implicit TLS for IMAP with password login. SMTP uses STARTTLS on port 587 or implicit TLS on other ports, with SASL PLAIN authentication inside TLS. A server requiring its own OAuth flow, plaintext, or IMAP STARTTLS falls outside this path. Proton Mail Bridge uses a self-signed certificate and supports both SSL and STARTTLS configurations. For the Proton preset, start Bridge, select SSL for both connections, and enter the Bridge username and password. The default ports are 1143 (IMAP) and 1025 (SMTP). Trust the Bridge certificate in the operating system before connecting. [Proton Mail Bridge TLS documentation](https://proton.me/support/bridge-ssl-connection-issue)

Google OAuth uses desktop client credentials. If you bring your own registered client, set `TACIT_GOOGLE_CLIENT_ID` and `TACIT_GOOGLE_CLIENT_SECRET`, or set `TACIT_GOOGLE_CREDENTIALS` to an installed-app credentials JSON whose client ID matches the configured ID. An end user signing into an already configured build does not register a separate app.

In account setup, choose **Fastmail** and then **Sign in with Fastmail** to use JMAP. gràmma registers its native OAuth client automatically, stores the refresh token in the system credential store and requests access to mail. JMAP uses [go-jmap](https://pkg.go.dev/git.sr.ht/~rockorager/go-jmap) for session handling and Mail methods. Fastmail OAuth is wired to the Fastmail session endpoint. Other JMAP hosts are not yet selectable. [Fastmail OAuth documentation](https://www.fastmail.com/dev/#oauth-at-fastmail)

## What the backend does

- **Sync and import.** Gmail uses the Gmail API, with history-based incremental sync and label/category handling. Fastmail JMAP imports the latest year first, then pages through the older archive and polls for subsequent server changes. Read status, flags and folder moves sync in both directions. Deleted messages on the server are removed from the cache. Manual accounts use IMAP folder discovery and allow folder-role overrides. Initial import prioritizes the most recent year and exposes progress to the frontend. The older archive can continue importing in the background.
- **Local search and threads.** SQLite FTS5 indexes cached messages. Search covers the local cache, so results can be incomplete while import runs. The backend also exposes conversation history, folder counts, cached address suggestions and QuotedBody parts for replies and quoted history.
- **Sending.** Drafts and outbox jobs persist across restarts. The outbox supports idempotent enqueueing, an optional undo window, and explicit retry for failed or uncertain sends. Fastmail OAuth accounts send via JMAP EmailSubmission. Gmail submits over SMTP with OAuth (XOAUTH2), and manual accounts submit over SMTP with password authentication. A job interrupted during delivery is marked uncertain because the server may already have accepted it.
- **Attachments and images.** MIME processing extracts attachment and inline-image metadata. Attachment bytes are stored separately in `<database-path>.blobs/` and deduplicated by content hash. The API streams uploads and downloads separately from message JSON. Remote image requests go through the daemon and are governed by its image policy and cache.
- **Optional local draft suggestions.** Configure `--local-agent-model` or `GRAMMA_LOCAL_MODEL` with a local GGUF model and make `llama-cli` available on `PATH`.

The cache is unencrypted. Credentials for managed accounts are stored separately in the OS credential store. Back up the database and its `.blobs` directory together with the daemon stopped. The local socket is protected by OS file permissions. The API rejects browser Origin headers, limits JSON requests to 8 MiB and accepts separate binary attachment uploads up to 256 MiB per file.

## Checks and API examples

```sh
go test ./...
go vet ./...
(cd quotedbody && go test ./...)
```

The Go suite exercises the local socket, cache, outbox, MIME and mock provider connections. See [API.md](API.md) for examples using the demo profile.
