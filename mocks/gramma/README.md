# gràmma

Tacit's mail app. It reads and sends real mail from Gmail, Fastmail and IMAP/SMTP accounts. grammad, a small local
daemon, keeps the mail in a cache on the computer and syncs it with the provider; the window is QML built on Tacit's
kit. [ARCHITECTURE.md](ARCHITECTURE.md) shows how the parts fit together.

![Reading a message](screens/read-Dune.png)

[walkthrough.mp4](walkthrough.mp4) clicks through the main flow in 38 seconds: signing in, mail arriving, a thread,
the mailboxes, search, reviewing the agent's reply and sending it, a new message, and a notification.

## The screens

| Screen | Files |
|---|---|
| Reading a thread, with the agent's drafted reply | `read-*.png` (Dune, Ember and Emerald wallpapers) |
| Reviewing the agent's draft before sending | `draft-*.png` |
| The mailboxes beside the list | `switch-*.png` |
| A message with no agent draft | `plain-Dune.png` |
| Writing a new message | `compose-Dune.png` |
| Search | `search-Dune.png` |
| An empty mailbox | `empty-Dune.png` |
| Just after sending, with Undo in the notch | `sent-Dune.png` |
| Adding the first account (the provider's page in the notch) | `setup-Dune.png` |
| Mail arriving after setup | `importing-Dune.png` |
| Settings | `settings-Dune.png` |
| New mail as a notification | `notify-Dune.png` |
| A send that failed offline | `offline-Dune.png` |

## What it follows

- Dark only. The window sits on a dark ground, the shell (the notch) is frosted glass, and the accent colour comes from
  the wallpaper.
- Actions are words. The one decision on a screen may be a filled pill. No outlined buttons, boxed fields, shadows or
  cards: space and hairlines separate things.
- The agent's work is always marked (a small piece of the thread line in the agent's colour) and says why in one line.
  Nothing the agent prepares leaves until the person sends it, and a sent message can be undone for 10 seconds.
- Gmail and Fastmail accounts sign in on the provider's own page, so the mail app never sees the password. IMAP
  passwords stay in the system's keychain.
- One signal per state, and everyday words in sentence case.

The values come from [Tacit's kit](https://github.com/ciscobugger/tacit-kit) and the design guide at
[design.tacitos.co](https://design.tacitos.co).

## Running it

See the [frontend guide](frontend/FRONTEND.md) for the macOS preview, Quickshell setup and tests, and the
[backend README](backend/README.md) for grammad and connecting accounts. `grammad --seed` serves synthetic mail
without an account.

With Tacit's shell and the native QML modules available on the import path, run the Quickshell entry point from this directory:

```sh
DUNE_SHOT="$PWD/read.png" qs -p frontend/gramma.qml
```

Use `DUNE_W` and `DUNE_H` to set the window size and `DUNE_SHOT_DELAY` to set the capture delay in milliseconds.

## Notes

The people, addresses and messages in the screens and the seeded mail are made up. The first sample content came
from lorenz's mail prototype.

Part of [#44](https://github.com/ciscobugger/tacit/issues/44). GPL-3.0, like the rest of Tacit's source.
