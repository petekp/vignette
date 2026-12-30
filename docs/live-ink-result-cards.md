# Live ink's result cards

`docs/live-ink.md` has the rest of live ink's rules.

When a session's turn ends with no reply, Vignette looks at the window again (`LiveNoteCards`,
`LiveChange`).

- **The before picture.** The note's own capture gives the part of the window round the pins: a
  point pin's tip or an area, with 64 pt round it, inside the web page when there is one (`LiveNoteCards.before`).
  It is the window without the tooltip or menu the note's picture shows, since one that has closed is not the session's change.
- **Herdr's own window.** No before picture, so no look and no result card (`LiveNoteCards.before`, `HerdrFocus.bundleID`).
  Its terminals change as any session works, so a change there says nothing of the ask. The turn's end is as below, for
  a window that didn't change. An answer the session draws still comes, as for any window.
- **The comparison.** At the turn's end it captures the window twice, half a second apart, and
  compares that same part of the window on a grid of 3 pt cells of colour. A cell counts when its
  red, green or blue moved more than 24 of 255 and did not move between the two later captures.
  That leaves out a caret or a spinner. Only the cells under the pins, with a 12 pt margin, decide.
  The pins' part changed when at least 2% of those cells counted, and at least 4.
- **Changed.** The window as it is now becomes the result card, from the session
  (`[live-ink] result card`, with `notes=` for the notes on that window it answers). The notes it
  answers say nothing more, whether or not their own part changed, and each takes a late answer
  on the card. An answer that comes after it, for as long as a turn may run (30 minutes), is
  drawn on that card, each mark at the words it names in the card's picture,
  with no page to keep the words to. It joins the card's drawing rather than making a second card.
- **Changed, in a window in front.** No result card when the window is the frontmost window of
  the frontmost app, on the screen, as the change is measured: the person is using it and sees the
  change (`LiveNoteCards.isInFront`, `[live-ink] no result card: the window is in front`). The notes
  the card would have answered end as when nothing changed. An answer that comes
  after it, for as long as a turn may run, is drawn on a fresh capture of the window, as an answer
  during the turn is.
- **Changed, in a window the person used.** No result card when the person pressed, scrolled or typed in
  the window between the send and the look, since the change may be their own
  (`[live-ink] no result card: the person used the window by=scroll`). Each note counts from its own
  send, and a note whose window was not used since still makes the card for the change under its own
  pins. The notes that changed end as when nothing changed, and an answer that comes later is drawn on a fresh capture, as
  for a window in front. `LiveNoteWindowUse` decides what counts, and `LiveNoteWindowUseWatch` listens,
  only while a note that can be compared waits for its turn.
  - A press or a scroll counts for the window under the pointer, not for its app. One on Vignette's own
    panels does not count, and neither does a scroll that coasts after the fingers lift.
  - Typing is counted, not heard, so it needs no permission: twice a second Vignette reads how many keys
    have been pressed in any app and which window is in front. Presses count when that window was in front
    for about a second before and after, with the keys not in Vignette, no ⌘, ⌃ or ⌥ held at the look, and
    no panel of another app, such as Spotlight, newly over it. So ⌘Tab out of the window does not count,
    and neither does typing there for less than about a second before leaving.
  - Input that another program posts counts too, since mouse utilities post the person's own scrolls again.
- **Unchanged, or can't tell.** No result card. A note's card that is still on the screen says Done in *session*, and one
  that has left stays away (`[live-ink] done with no result card`). A window that closed, was minimized, is on another Space or
  changed size can't be told.
- **Vignette stopped waiting.** Nothing more. The card already said Sent to.
- **Known gaps.** The part compared stays at its place in the window, so content the session
  moved away counts as a change there. A change the session makes in a window the person also used
  gets no card. A window that changes by itself, as a terminal with a running command does, still gets
  one. A press in a menu, a sheet or another window of the same app does not count, and neither does one
  in a window of Vignette's own.
- **The log.** `[live-ink] landed changed=` or `[live-ink] nothing changed under the ink` gives
  the outcome.
