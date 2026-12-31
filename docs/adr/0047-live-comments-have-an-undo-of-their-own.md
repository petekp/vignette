# Live comments have an Undo of their own

Status: accepted, 2026-12-31. Pete picked "Their own Undo" on 2026-12-31. The stack's timeline (ADR 0029) stays as it is.

A comment on the live screen could be lost for good: Esc or Return on a comment the person had emptied took it, and
nothing brought it back. Pete: "pretty much any mutation a user makes should enter the history stack".

## What happens

The unsent comments of live ink have one history. With the chord held, Z takes back its newest step. The stack's
⌘Z and the annotator's keep to screenshots, and never reach a live comment. While a comment's field is open, ⌘Z is
the field's, as in any text field.

A sitting with a comment is one step once its field closes. The history finds its steps by comparing the comments as
they are with how it last saw them, so no code that changes one has to report it. `docs/live-ink-undo.md` has the rules.

## What was weighed

- Steps in `UndoTimeline`, so that one ⌘Z covers everything. The stack has the keys only while it is up, and a live
  comment has no field open once it is gone, so there would be no ⌘Z to press over another app. A ⌘Z in the stack would also
  change comments the person is not looking at.
- ⌘Z held as a hotkey after a comment goes. It would take ⌘Z from the app the person is in.
- Steps recorded where each change is made. A pin's words change in about a dozen places, and one left out would lose
  words with no sign of it.
- An `UndoManager` per comment. A comment that is gone has none, and the order across comments would be lost.
- A field that opens on each Undo. With the keys in it, the next Z would be a letter.

## What it costs

There is no Redo with the chord held. Shift ends the chord, and a second key would be one more to learn.

Z with the chord is not the frontmost app's while there is a step to take back. While VoiceOver runs, live ink leaves
the key to it, so Undo is then only the field's.

The history is not stored: quitting Vignette, or turning live ink off, ends it.
