# gràmma frontend

gràmma loads mailbox, search, thread and saved draft data from local grammad over its Unix socket. The workspace owns a UI session and the editor keeps a working copy. DraftSync writes changes after 400 ms or immediately after attachment changes and before sending.

## macOS preview

From `mocks/gramma/frontend`, with Xcode Command Line Tools, CMake, Python 3, desktop Qt 6.8+, Git, and a sibling `tacit-kit` checkout:

```sh
./mac-preview/run.sh
```

Pass `draft` to start in the draft view or `html` to open the sample newsletter. Set `QT_ROOT` if Qt is outside CMake's search path and `TACIT_KIT_DIR` if the Kit is elsewhere. For Qt Creator, open `mac-preview/CMakeLists.txt` with a desktop Qt kit.

CMake fetches a pinned version of litehtml on the first build. The launcher builds the versioned host and stages the Kit and its fonts in the ignored `mac-preview/build-local/` directory. The staged copy gets 90% typography. The Mac host draws the Tacit window ground over native blur. Free areas can be used to drag the window.

Saving a mail QML or JavaScript file reloads the view in place and preserves the local mail model. A load error leaves the last working view open and is printed in the terminal. Restart with the launcher after changes to the native host or the staged Kit.

The **Preview** menu can simulate incoming mail, connectivity and sign-in, undo a send, or reset the session. **Preview → Palette** switches between Dusk, Moss and a Tacit `colors.json` file. Set `GRAMMA_PALETTE` to `dusk`, `moss` or the JSON file's absolute path to choose it at launch. A neighbouring `seethrough.json` can set the glass scale.

## Behaviour and boundaries

- The reader and message list share the window at wider sizes. At narrow widths they become separate views, with the mailbox menu providing access to folders, accounts and settings.
- Demo messages are seeded by grammad. SQLite stores message content and attachment references. The daemon streams attachment bytes from its blob directory.
- Expanded HTML messages use litehtml, pinned to an upstream commit and patched in `html-engine/litehtml.patch`. It draws with a QPainter backend taken from the Qt Project’s qlitehtml and kept in `html-engine/`. The reader draws bounded tiles and loads images through grammad. Mail scripts and embedded navigation are unavailable. Clicking an HTTP(S) link opens it in the default browser. Plain text remains the fallback if the HTML module or rendering is unavailable.
- Quickshell starts through `gramma.qml` with the `Gramma.Mailbox` module on its QML import path. Set `GRAMMA_SOCKET` to use a separate daemon.


Reading caches have separate owners:

- `grammad` owns SQLite metadata and content-addressed image/attachment files. Message JSON contains `gramma-image:` references, not image bytes. The image GET uses `Cache-Control: only-if-cached` by default and returns HTTP 504 for a cache miss. A normal GET lets grammad decide using explicit message consent, the per-account sender rule, then the app-wide default. A cache-only miss returns that decision in `X-Mail-Image-Origin-Allowed` so the bridge can display remote-only progress before a normal GET. The server checks permission again for that GET; client headers cannot grant origin access. “Load images” persists message consent through its separate action endpoint. Original HTML URLs remain the lookup keys. Deleting the last message reference queues the file for cleanup.
- The frontend receives compact list previews and prefetches conversation JSON only for rows intersecting the list viewport. Visible conversations and the last three visited conversations may stay in memory; a background sync revalidates recent content without hiding it.
- `HtmlCache` retains the three most recently used HTML views. Parked views retain their width and are frozen. Multiple currently expanded thread bodies remain live; idle views beyond the limit are destroyed. No unopened mail is prerendered.
- The HTML reader reads allowed image references asynchronously over the private grammad socket. External URLs remain blocked until the user allows a download. Existing local references display without that prompt. The draft editor has its own editable-image hydration path.

The editor supports bold, italic, links and bulleted lists. Drafts and the local send queue keep both plain text and formatted HTML. Paste uses plain text to keep the editor's typography consistent.

For Quickshell development, build the three Qt modules and include their absolute QML paths. From this directory, with the same Qt installation used by Quickshell:

```sh
mail_build="$(mktemp -d)"
for module in mailbox-engine html-engine editor-engine; do
    cmake -S "$module" -B "$mail_build/$module"
    cmake --build "$mail_build/$module" --parallel
done
export QML_IMPORT_PATH="$mail_build/mailbox-engine/qml:$mail_build/html-engine/qml:$mail_build/editor-engine/qml${QML_IMPORT_PATH:+:$QML_IMPORT_PATH}"
```

Run the Tacit Quickshell entry point with this environment and `curl` on `PATH`. The Mac launcher builds all three modules and sets its own import path. Without the editor module, the composer remains usable in plain text.

## Checks

From `mocks/gramma/frontend` with Node 18+ and Qt tools on PATH:

```sh
node tests/state.test.cjs
python3 mac-preview/prepare.py
sh ../tests/run_qml_frontend.sh
```

The QML runner starts a temporary Unix socket for deterministic image-cache and origin responses.

Run the backend walkthrough with `sh ../tests/run_grammad_frontend.sh` after building the Mac preview. It exercises the shared workspace with a real grammad, saved replies, inline GIFs and PDF attachments across restarts.
