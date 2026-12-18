# Design council

A way to review a surface from screenshots alone: three independent reviewers (Opus, Sonnet and Haiku, as subagents
that see only the pictures and the brief) score it and list problems, most important first. One change is made per
round, the screens are taken again, and the round's scores go in the commit message ("round 13: Opus 7, ...").

- `shoot-settings.sh <folder> [language]` renders the Settings screens 01 to 12 (as it opens, two menus, a signature
  being edited, an account opened, one to sign in again, removing an account, a folder not found and its
  menu, a new app password, a local copy kept, a narrow window), with two accounts at a provider as on Tacit; `brief-settings.md` is their brief.
- `shoot-list.sh <folder> [language]` renders the top of the mail list (01 the inbox's first category, 02 the second
  chosen from the keyboard, 03 a narrower window) with one account whose inbox the provider sorts into categories,
  with close-ups in `<folder>/crops`; `brief-list.md` is their brief.
- `later/` keeps the record of Later and Send later, which have been taken out of the app: the brief for their
  screens (`brief-screens.md`), and the written concept for Later, Send later and Remind me with the brief its
  reviewers had (`concept.md`, `brief.md`).

Check every screen yourself before a round, and give a reviewer the brief and the folder, nothing else. Keep the
folders of rounds outside the repository. The screens use the synthetic fixture in
`frontend/tests/fixtures/mailbox.js`; its day names ("Monday", "Yesterday") are fixed English strings.
