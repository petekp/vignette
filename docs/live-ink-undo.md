# Live ink: Undo

How a person takes back a change to a comment they have not sent. The rest of live ink's rules, and which file owns
which part, are in `docs/live-ink.md`. ADR 0047 says why live comments have a history of their own.

- With the chord held, Z takes back the newest change to an unsent comment, and each further Z the one before it
  (`LiveInk.undoLastChange`). Each logs `[live-ink] undo changed=<n> back=<n> gone=<n> left=<n>`.
- These are the steps (`LiveCommentHistory`, a pure value; `LiveCommentHistoryTests`):
  - Placing a pin and its first words are one step. Undo takes the pin off. A pin that never had words leaves no step.
  - The changes to a comment in one sitting are one step. A sitting runs from the field taking the keys on the pin
    until it loses them, goes to another pin or closes. Words recognised after that belong to the sitting they were said in.
  - A comment that goes with its words is one step, as with the trash in its note, and so are comments that go together, as with
    `vignette://live-ink-clear` or their window closing. One the person emptied first comes back with the words it had
    before they deleted them, and what they changed before that is a step of its own.
  - A move or a resize of a comment's box is one step, and so are arrow keys pressed less than a second apart. What was written before it is a step
    of its own. Undo puts the box back and leaves the words as they are. Its step is passed over while the box cannot move, as after its
    window closed. In a window that is smaller now the box goes back as near as it fits.
  - Sending makes no step, since Don't send, Esc and an ask's × take that back. The steps of a sent comment are
    passed over. They count again once it is unsent again.
- A step counts only when the person sees its comment, as Return and Esc pass over one out of sight: not one under other windows, on a
  minimised window or on another Space. A comment that is gone counts when its window is on the screen now, covered or not. It counts too when that window has
  closed, since it then comes back on the screen. Steps passed over stay, and count again once their window is back (`LiveInk.undoSight`). Of comments that
  went together, an Undo brings back those that count and leaves the rest of the step.
- The history finds the steps itself. `LiveInk.followChanges` shows it the comments before each wait of the main run
  loop, and it compares them with how it last saw them. So code that changes a comment tells it nothing.
- The history holds the newest 100 steps, until live ink is turned off or Vignette quits. Nothing is stored.
- A comment that comes back is unsent, with its number when that is free, its box, and the place on its window. It takes back the answer's mark
  it was made from, when that is still on the screen. It appears as a pin just placed does, and one that goes fades as any
  pin does.
- No field opens while the chord is held: it would take the next Z as a letter. As the chord is let go,
  the field opens on the comment changed or put back last, with its caret where it was (`LiveInk.openFieldOnUndone`). It stays closed when
  that comment went, is out of sight, or a key cut the chord short.
- Z is a Carbon hotkey (`HotKey`, no permission), held with the chord's modifiers only while the chord is held, no field
  is up or its comment's box is selected and its newest step is a move, no press is under way, no menu is being closed and a step counts (`LiveInk.holdUndo`). At any other time Z is the app's in front, and ends the
  hold as any key does. The key is the one that types z with ⌘ in the keyboard layout in use.
  `ModifierChord` leaves it to the hotkey as it does Esc. Until it comes up, its repeats take back nothing more and reach
  no app and no field, also with the chord let go first.
- While VoiceOver runs, Z is left to it: ⌃⌥ is VoiceOver's own pair. The trash asks for a second press then (`docs/live-ink-note.md`).
- With a comment's box selected, the chord and Z take back that box's moves and nothing of another comment.
- With a comment's field open, ⌘Z and ⇧⌘Z are the field's, as in any text field, also while its box is selected. A step of it ends after three
  words and at a pause of a second (`LiveTypingUndo`), where AppKit would make one step of all that was typed.
- There is no Redo with the chord held: Shift ends the chord.
- A comment Esc took while its spoken words were still being recognised comes back by itself when they arrive, unsent and with
  no field (`LiveInk.bringBackPins`). It makes a step as one just placed does. Its words make no comment go by itself: once the last are
  in, they wait for Return, as on a pin Don't send gave back (`LiveInk.keepWordsThatBroughtPinsBack`).
- A comment the trash took while its spoken words were still being recognised stays gone. Those words go into its step as they arrive, so
  Undo brings back all of them (`LiveInk.hearOnDeleted`). After an Undo that came before the last of them, they go to the comment.
- `[state] liveInk.undoSteps` is how many steps count now, and `undoHeld` whether the key is held.
