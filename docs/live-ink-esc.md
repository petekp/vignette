# Live ink: Esc

How Esc backs out of live ink, one step per press. The rest of live ink's rules, and which file owns which part, are in `docs/live-ink.md`.

- Esc backs out of live ink one step per press, the first of these that applies (`LiveEscape.next`,
  a pure function of what is up; `LiveEscapeTests`):
  0. Cancel the hold (`cancel-hold`, `LiveInk.cancelHold`), while the chord is held or a stroke
     outlives it: nothing is sent, this hold's ink and stroke fade as a discarded note's, listening and
     the microphone stop, and a note opened in the hold closes. One from before stays. Pending ink
     and picks go as a release takes them back (`docs/live-ink-note.md`). An erase in the hold, and a
     pick that joined its note, are not undone.
  1. Discard the note (`discard-note`), while it has the keys, right after the release or in that tail: listening
     stops and its ink, which no ask was about, goes. Or close Reply's field, keeping its draft.
  2. Stop the newest ask under way or waiting its turn (`LiveInk.cancelAsk`, `LiveAsks.cancellable`),
     one per press, with its note and any reply. After an ask sent with Return (`cancel-ask`)
     ink that was new is new again, and the note opens on it with the keys and the ask's words; a note up already takes the keys and keeps
     its words. An ask `liveInkSendWhenQuiet` sent (`discard-ask`,
     `LiveAsks.Ask.sentOnRelease`), or one with no ink, takes its ink and words: no note opens. A follow-up
     from a button puts the earlier answer back, even once its reply streams.
     Nothing says it failed. Stopping the ask the responder is answering interrupts its turn
     (`LiveResponder.cancel`), and the next ask waiting goes. An ask to a session is a step only with a
     send grace, until its send is stored: one stored after all is withdrawn
     (`LiveNoteCards.unsend`). Once stored, the card's Don't send takes it back.
  3. End the tour: the focus run, and the steps still to show.
  4. Close the newest answer in sight, one per press, as its × does
     (`LiveAsks.newestAnswerToClose(inSight:)`, then `dismissed`): its reply, buttons, marks and the
     ink only it was about leave. An answer on another Space stays. A failure's reply counts.
  5. Clear what is left (`clear()`), ending the conversation.

  After a release that opens or keeps the note, steps 1 and 2 apply wherever the pointer is, to a
  note without the keys too (`LiveEscapeAfterRelease`), until a press off the ink, a switch to
  an app (not Vignette returning the keys), or no note or ask from it is left. Otherwise steps 2 to 5 apply only
  while the pointer is on a mark or a reply on the active Space (`LiveInk.pointerIsOnInk`), and none
  while the note is up without the keys.

  `LiveInk` holds Esc as a Carbon hotkey (`HotKey`, no permission) while `LiveEscape.next` has a step
  and nothing else has Esc (the stack, the annotator, the note's target menu), with the chord's
  modifiers while it is held. `ModifierChord`'s poll cannot tell which key went down, so it ends the
  chord one poll later, after the hotkey. An Esc the hotkey misses, as ⌘⌥Esc (Force Quit), cancels
  only if still down as the chord ends. After `cancel-hold` the chord's Esc is held until Esc
  comes up; its repeats do nothing. While `LiveKeyTap` is on, Esc under the chord goes on as whichever
  of the two the hotkey is held with (`docs/live-ink-typing.md`). The note's and Reply's `cancelOperation:` reach
  `LiveInk.escape` only for a press the held key misses. Each press logs `[live-ink] esc <step>`.
  `[state] liveInk.escape` is the next step or null, `escapeHeld` whether the key is held, and
  `escapeAfterRelease` whether Esc is live ink's after the release.
