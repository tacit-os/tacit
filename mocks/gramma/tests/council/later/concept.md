# Time in gràmma: Later, Send later, Remind me

gràmma is a desktop mail app. Three features deal with time, one per need:

| Need | Feature | Offered on | Waits in |
|---|---|---|---|
| "Not now; show me this again later." | Later (L) | a conversation in the inbox whose newest mail is someone else's | Later |
| "Write now, deliver later." | Send later (Ctrl+Shift+Enter) | a draft, in the editor | Scheduled |
| "I am waiting for an answer and must not forget it." | Remind me (M) | a conversation whose newest mail is mine | Reminders |

The newest mail that is not automatic decides between Later and Remind me, so a conversation never offers both and never
holds both. A waiting conversation can still be archived to clear the inbox; its reminder stays.

The words sit in the conversation's header and its row menu, and Send later beside Send, each with its key shown beside
it. A word that does not apply is not shown.

## One pattern

1. **Set.** The word opens a menu: a heading that says what will happen; the times, numbered 1, 2, 3 as shown, each
   with its day and hour beside it; for Later and Send later also "Choose a day and time" (a small chooser in place:
   Tab moves through its fields, Enter sets, Esc goes back to the menu). Later and Send later move the thing to their
   place at once; Remind me leaves it where it is and lists it in Reminders. Every change holds here at once; grammad
   carries it to the provider when it can. The notice says what happened, in the past tense, with Undo (also Ctrl+Z).
   Nothing asks first.
2. **Wait.** The place lists what waits, each row with its time and no symbol, earliest first; under its title one
   fixed line says where the time is kept. The place shows only while something is in it. In the header, after the
   time ("Back Thu 08:00", "Sends Thu 08:00", "Reminder Sun 08:00"), and in the row menu: the word again, which moves
   the time, and one way to end it (key X), whose notice also has Undo. Send later alone adds Send now, because sending
   is what the person came to do.
3. **Come due.** The computer keeps the time (grammad, gràmma's mail service). What happens then is each feature's own,
   but Later and Remind me end the same way: the conversation leaves its place and stands at the top of the inbox, not
   as new mail (read state and date as they were), with one line in a quieter ink saying why ("Back from Later", "No
   reply since Thu") until it is opened; opening clears the line and the top position. Only a reminder also uses the
   notch (below).

**Who counts as someone else**, for Later and Remind me alike: a sender who is not me (none of my accounts or aliases)
and whose mail is not automatic. gràmma judges automatic mail (out-of-office, auto-replies, delivery failures) by its
headers; such mail shows as what it is and changes nothing. **My mail** is mail I sent; a scheduled mail counts only
once it goes.

## Later

- Heading "Back in the inbox": This evening, Tomorrow morning, Monday morning, Choose a day and time.
- The conversation leaves the inbox and is archived at the provider. Notice: "Moved to Later; back tomorrow at 08:00",
  with Undo. Under the place's title: "Kept by this computer; archived everywhere else until it is back".
- When due, it comes back as in step 3.
- Mail from someone else ends the time and brings it back at once as the new mail it is; the mail is the news. My own
  mail ends the time too: the conversation stays archived and, its newest mail now being mine, offers Remind me
  instead. Sent from here, the sent notice says it once: "Sent; no longer in Later". A reply scheduled meanwhile
  changes nothing until it goes; if Later comes back first, the scheduled reply is there to see.
- Ending: X is "Bring back now" (notice "Moved back to the inbox", with Undo). Moving it out of the archive on any
  device, the inbox included, or deleting it, ends the time; reading or starring does not. Done here, that notice says
  it once ("Moved to Trash; no longer in Later"), and Undo restores both.

## Send later

- Heading "Send": This evening, Tomorrow morning, Monday morning, Choose a day and time.
- The draft leaves the editor for Scheduled. Header: "Sends Thu 08:00", with Send now, Send later and Cancel sending.
  Notice: "Scheduled for Thursday at 08:00", with Undo. Under the place's title: "Sent by this computer at its time; a
  draft on your other devices until then".
- When due, it goes as Send sends: it leaves Scheduled for Sent, with its sent time. Send now does the same at once; it
  is Send, with Send's undo time and failures.
- It goes within 15 minutes of its time or not at all; while it tries, the row says "Sending". If it cannot go, its
  row stays in Scheduled in the risk tone with the warning symbol, naming the cause: "Not sent Thu 08:00 · the computer
  was off", "· Gmail can't be reached", or what the provider answered ("· Gmail refused it: the attachment is too
  large"), with Send now, Send later and Cancel sending; when the provider refused it, only Cancel sending, to change it
  in Drafts. The notch says the same: "Not sent on Thursday at 08:00 · Gmail can't be reached · Re: The Dusk and Moss
  pass", with Send now and Show.
- Edited on another device, it still goes at its time, in its newest version. Sent or deleted there, the schedule ends.
- Ending: X is "Cancel sending": it is a draft in Drafts again, to change. Notice "Sending cancelled; back in Drafts",
  with Undo.

## Remind me

A reminder about an open matter, not a piece of mail: nothing pretends to arrive. (Examples: my mail went on Thursday
4 December; the reminder is set the same day.)

- Heading "Remind me if nobody replies": In three days, In a week, In two weeks, counted in days from today and landing
  at 08:00, with the day beside each by the distance rule ("Sun 08:00", "11 Dec 08:00", "18 Dec 08:00"). There is no
  chooser.
- The conversation stays where it is, inbox or archive; its row there carries "Reminder Sun" in a quieter ink. It is
  listed in Reminders, "Reminder Sun 08:00", and its header says the same, with Remind me and Remove reminder. Notice: "Reminder set for Sunday at
  08:00", with Undo. Under the place's title: "Kept by this computer; due when it is on".
- Mail from someone else in the conversation ends it, also once due, and brings an archived conversation back to the
  inbox as the new mail it is (grammad moves it where the provider does not). One reply is enough when several people
  were asked, as the heading says. The mail is the news.
- Whenever my mail goes in the conversation, waiting or due, the same span counts again from it; the sent notice says
  it once: "Sent; reminder moved to Wednesday at 08:00".
- When due, grammad first checks the conversation at the provider. If there is still no reply, it comes back as in step
  3 ("No reply since Thu") and leaves Reminders; the reminder is then done. Its header offers Follow up and Remind me
  (which sets a new one) until it is opened.
- Unlike Later, which the person chose to see again, a reminder exists so that silence is not forgotten; so it also
  uses the notch: "No reply from Mara and 2 others since Thursday · The Dusk and Moss pass", with Follow up. Several at
  once: "3 conversations without a reply", with Show.
- If the check cannot be made, the Reminders row says "Couldn't check for replies · Gmail can't be reached" in a quieter
  ink, and grammad tries again. A day after the time it comes due anyway, saying what is known: "No reply known since
  Thu · Gmail can't be reached". A delivery failure shows in the conversation as what it is, at once.
- Follow up opens a reply to everyone the mail went to, on the reply key. If the person lets the agent draft replies (a
  setting), the agent writes it as Follow up opens it, marked with its sparkle, to read, change and send; the agent
  never sends. Closed unchanged, it is dropped; changed, it is a draft like any other.
- Ending: X is "Remove reminder" (notice "Reminder removed", with Undo). Deleting the conversation, or moving it to
  Trash or Spam, ends it too, said once in that notice ("Moved to Trash; reminder removed"), and Undo restores both.

## Rules all three share

- Named times, one name for one moment: This evening 18:00, Tomorrow morning 08:00, Monday morning 08:00 (left out on
  a Monday). Before 05:00 the next 08:00 is called "This morning". A time already passed, or the same moment as one
  above it, is left out; with none left, Later and Send later open the chooser directly, under the same heading.
- Times are on the computer's clock and keep their wall-clock time across a change of zone or summer time. Rows,
  headers and menus write them short ("18:00", "Thu 08:00", "12 Dec 08:00"), sentences in words ("today at 18:00",
  "tomorrow at 08:00", "Thursday at 08:00", "12 December at 08:00").
- If the computer was off, Later and reminders happen when it is on again; several reminders come in one notification.
  Send later does not catch up (see its rule).
- The notch is used only for a reminder that fell due and a mail that was not sent. A dismissed notification loses
  nothing; the conversation keeps its line.
- Symbols: none on waiting or returned rows; the warning symbol in the risk tone on a mail not sent; the agent's
  sparkle on its draft.
- Undo on a notice that says two things undoes both.
- Lines in the notch and in rows join their parts with " · "; contractions throughout ("can't", "couldn't").
- Keys: L, M and Ctrl+Shift+Enter set or move; X ends, wherever an ending word is shown; the digits pick a time in an open
  menu; Esc closes it; Ctrl+Z undoes while a notice shows. Every other word is reached by Tab and Enter. Letters work
  outside text fields only.
