# Live ink: Esc

How Esc backs out of live ink, one step per press. The rest of live ink's rules, and which file owns which part, are in `docs/live-ink.md`.

- Esc backs out of live ink one step per press, the first of these that applies (`LiveEscape.next`,
  a pure function of what is up; `LiveEscapeTests`):
  1. Drop the press under way, with any area it was drawing (`cancel-press`). The hold goes on. Or put a comment's box that is
     being dragged back to where the drag began (`cancel-drag`, `docs/live-ink-boxes.md`).
  2. Take off a pin that waits for a menu to close (`drop-waiting-pin`), when it has no words. The field
     stays on the pin it was on, or stays closed, and the other pins stay.
  3. Close the sessions an `@` in the comment field lists (`close-session-list`), and take the `@` and the
     words after it out of the comment. The field stays open, with its target.
  4. Take back a Return that waits for the last words heard (`take-back-return`, `docs/live-ink-pins.md`). Nothing is sent, the field
     stays open, and the words still come into it. They are not sent by themselves either.
  5. Close the comment field (`close-field`), while it has the keys or right after the release. A pin
     without words goes with it, and one with words stays. One whose spoken words are still being recognised comes back when they arrive. While the chord is held, what is said next waits
     for the next pin. With no pin, the note by the pointer goes with its words, and so do words heard in
     the 0.3 s after the release.
  6. Take the unsent pins in sight that have no words off the screen (`discard-pins`), once the field is closed, while the
     chord is held, right after the release, or with the pointer on one of them. An answer's marks they
     took come back. A pin with words stays, whatever the pointer is on (`LivePins.takenByEsc`). To remove one, the person
     opens it and clicks the trash in its note (`docs/live-ink-note.md`), or empties it: Return or Esc then takes it. Undo brings it back (`docs/live-ink-undo.md`).
  7. End the hold (`cancel-hold`), while the chord is held or a press outlives it. Listening stops and
     words heard for no pin go.
  8. Close Reply's field, keeping its draft (`close-reply-field`).
  9. Stop the newest ask under way or waiting its turn (`cancel-ask`, `LiveInk.cancelAsk`,
     `LiveAsks.cancellable`), one per press, with its note and any reply. The × on an ask under way stops that one
     the same way. Its pins are unsent again with their words, and the field opens on the newest, also when the ask
     went by itself as the person stopped talking (`liveInkSendWhenQuiet`). A follow-up from a button puts the earlier
     answer back, even once its reply streams.
     Nothing says it failed. Stopping the ask the responder is answering interrupts its turn
     (`LiveResponder.cancel`), and the next ask waiting goes. An ask to a session is a step only with a
     send grace, until its send is stored: one stored after all is withdrawn
     (`LiveNoteCards.unsend`). Once stored, the card's Don't send takes it back.
     A comment with pins leaves before its send is stored, and Esc still takes it back until then. Of these and the
     asks under way, Esc stops the one the person sent last (`LiveInk.newestToStop`).
  10. End the tour (`end-tour`): the focus run, and the steps still to show.
  11. Close the newest answer in sight (`close-answer`), one per press, as the × on an answer does
     (`LiveAsks.newestAnswerToClose(inSight:)`, then `dismissed`): its reply, buttons, marks and the
     pins only it was about leave. An answer on another Space stays. A failure's reply counts.
  12. Clear what is left (`clear-ink`, `clear()`), ending the conversation. Never while a pin is unsent, in
     sight or not, since its words would go too. So when
     only pins with words are left, Esc is the app's, wherever the pointer is. With only pins without words left and the
     person gone elsewhere, Esc inside a pin's area, off its outline, is the app's too.

  While an input method or a dead key composes text in the field with the keys, the comment's or Reply's, steps 3 to 12
  wait: the hotkey is let go, and Esc is the input method's, as in any app (`Snapshot.composing`). An input method with
  no use for Esc leaves its text, which the field then takes back. The Esc that ends the composition does nothing else,
  nor do its repeats, and the next one closes the field (`LiveComposingField`). After a dead key, macOS types the accent
  alone. With the chord held, they wait only while `LiveKeyTap` takes the chord's modifiers off the keys typed in the
  comment. Without that no field gets a plain Esc (`Snapshot.escapeKeepsChord`), so Esc takes its step: it closes an
  older comment the hold has not gone to, or ends the hold when the text is in Reply's field.

  ⌘W in the comment field takes Esc's step (`NoteContent.performKeyEquivalent`), and gives the input method an Esc while text is being
  composed. Left to AppKit, it would close the popover alone, with its pin still open and any dimming still up.

  macOS's inline predictions and maths completions are off in both fields (`LiveTextField`): AppKit shows them as marked
  text, as it does text being composed, so each would cost an extra Esc.

  After a release that opens or keeps the field, and after a Don't send that puts pins back, steps 4, 5, 6 and 9
  apply wherever the pointer is, to a field without the keys too (`LiveEscapeAfterRelease`). They do until a press off
  the marks, a switch to an app (not Vignette returning the keys), a window outside Vignette taking the keys from the
  field, or an ask failing and giving its pins back, or until no field, unsent pin without words or ask from it is
  left. Otherwise steps 9 to 12 apply only while the pointer is on a mark or a reply on the active Space
  (`LiveInk.pointerIsOnInk`), and only steps 1, 2 and 7 while the field is up without the keys.

  A launcher's panel, as Spotlight's or Raycast's, takes the keys with no press and no app becoming active, so the
  field losing the keys is the only sign of it (`LiveNotePopover.onKeysTaken`). Esc then closes the launcher, and the
  comment stays open with its words. As the launcher closes, macOS makes the field's window key again, and the field
  keeps those keys, with its caret where it was (`KeysTaken`). It gives them back if a click took them, or if the
  person has pressed a mouse button or gone to another app since, and a click on the field takes them. A field that let
  go of the keys itself, as for the stack or as its window is minimised, and one that lost them to a window of
  Vignette's, leave Esc as it was.

  `LiveInk` holds Esc as a Carbon hotkey (`HotKey`, no permission) while `LiveEscape.next` has a step
  and nothing else has Esc (the stack, the annotator, the note's target menu), with the chord's
  modifiers while it is held. `ModifierChord`'s tap hears Esc before the hotkey does and leaves it to it. Its poll
  cannot tell which key went down, so it ends the chord one poll later, after the hotkey. An Esc the hotkey misses, as ⌘⌥Esc (Force Quit), takes its step
  only if still down as the chord ends. After any step taken with the chord held, the chord's Esc is held
  until Esc comes up; its repeats do nothing and do not end the hold. While `LiveKeyTap` keeps keys for the
  field, or the field has them, Esc goes on as whichever of the two the hotkey is held with, and the keys
  typed for a press or a pin it takes back go with it (`docs/live-ink-typing.md`). The
  field's and Reply's `cancelOperation:` reach `LiveInk.escape` only for a press the held key misses. Each
  press logs `[live-ink] esc <step>`.
  `[state] liveInk.escape` is the next step or null, `escapeHeld` whether the key is held, and
  `escapeAfterRelease` whether Esc is live ink's after the release or a Don't send.
