# Live ink: the note

The note that ink gets, where it hangs, speaking while drawing, and the numbers on the person's strokes. The rest of live ink's rules, and which file owns which part, are in `docs/live-ink.md`.

- Ink no ask has been about always has its note, `LiveNotePopover`, a macOS popover. There is one
  note for all of that ink, since what is typed applies to all of it (`LiveAsks.noteInk`: drawn or
  picked, and taken out of the note by an ask about it). Ink opens it once the pen holds still,
  as the next item says, hung from the newest ink. Drawing more while it is up keeps the same note, with its words, its
  target and its caret, and slides it on a spring to hang from the newest ink, as a
  reply slides between stops. The note leaves only when its ink does: Return asks about it, Esc takes
  it back, or it is erased, cleared, gone with its window, or live ink is turned off. While the stack or
  the annotator holds the screen, the note hides and lets go of the keys (`LiveNotePopover.standAside`).
  It comes back as it was, without the keys, once they are gone (`LiveInk.bringNoteBack`). That is
  checked before each wait of the main run loop, as Esc's hotkey is. A click elsewhere takes the keys and leaves the
  note where it hangs, inactive: its glass draws as macOS draws a window that is not key, the caret
  goes, the words dim to 55% and the ↩ fades, since Return does nothing until the note has the keys
  again. A click on it, or the chord let go, gives them back with the caret where it was, and the
  list of targets is read again, so a session started meanwhile is there; a target picked by hand
  stays (`DestinationChoice`). A chord cut short by a key, as a window manager's ⌃⌥-arrow is
  (`HeldChord.Change.interrupted`), gives the note the keys only when ink was drawn. While the note has the keys, what is typed under the chord is its words (`docs/live-ink-typing.md`). The note hangs
  from a view of the overlay that draws its newest ink (`LiveMarksLayer.hang`), as a reply does, so it
  moves with that ink's window, the windows in front of it cover it, it stays on its Space, and it
  fades as the ink fades with a minimised window (`LiveNotePopover.follow`). The note and the reply
  are both a `HangingPopover`, which owns where a popover hangs: its host view, edge and mark, the
  slide, the fade with its mark, and showing it again when its window comes back. It follows the system's
  appearance. Its window is a non-activating panel, so its field takes the keys while the app the
  person was in stays in front. Closing it while it has them gives the keys back at once
  (`letGoOfKeys`), because AppKit counts Vignette as active while the field has them. A press with
  Control held makes Vignette the frontmost app even on a non-activating panel (measured on macOS 15:
  the chord's press activated it, and the same press without modifiers did not). The tap's presses
  reach no window, so inking leaves the app the person was in at the front. Only when macOS refuses
  the tap does each press of the chord activate Vignette. The keys go back through `FocusReturn`, as the annotator's do: to the Vignette window
  that was key when the chord went down (`sessionStarting`), or else to the app the person was in:
  activated when Vignette is frontmost, and by Vignette letting go when that app still is, since
  activating a frontmost app leaves the keys where they are.
  The note does it when it closes or loses the keys, and inking that leaves the note without them
  does it when the chord is let go (`[focus] live ink …: returned to …`). Under the words
  is its target: the agent's logo and the project, on a button that opens the list of targets, as
  Down does. Return asks about the ink no ask has been about, or, with none, about the
  ink asked about last, or by the pointer, about the window under
  it. A follow-up from an answer's button or its Reply field is about what its ask was
  about, never the note's ink, and the note stays with its words. ⌘⌫ deletes the typed line, as in any text field. Its target starts on a session chosen lately, the session building the page, or a
  responder (`docs/live-ink-sessions.md` says which), and lists the sessions Send lists after the
  responders. Tab picks the next target in that list and
  Shift+Tab the one before, round from either end, without opening it. Down opens it. Return settles the note into the look of
  the conversation over 0.18 s (`NoteContent.settle`): the target's button loses its background and
  chevron, its label greys, the ↩ fades and the rim light starts. The conversation, the reply's
  popover, then comes up over it at the same size with the same pixels, and the note goes three
  display refreshes later (`LiveNotePopover.handOver`, `WindowRemoval`). The note's alpha drops to
  0 in the commit that shows the conversation, because two glass popovers over each other darken for
  the frame they share. On the screen the person's words stay in a popover and never turn into a
  drawn note; a card still draws them as a note tag. For a session the conversation leaves with the
  ink, as a card (`docs/live-ink-sessions.md`). A session can take the note before the handover is done (about 40 ms in
  the VM). The handover then stops, and the note itself leaves with the ink, on the conversation's
  timing (`LiveMarksLayer.popoverLeave`).
- Ink joins its note once the pen has been still for `ui.liveInkHoldSeconds` (1.2 s) with the chord
  held (`LiveInkHold`, `LiveInk+Hold.swift`, `LiveInkHoldTests`). Until then the ink is pending. It
  is drawn, but no ask is about it, and `newInk` leaves it out. When the pen lifts, light fills the
  gel of the pending ink for those seconds (`HoldFillBand`, `LiveMarksLayer.fillHeld`, drawn by
  `gelLight` in `InkGel.metal`). A thread of light runs along the gel's middle and spreads to its
  edge behind a soft, round front, with a glow round it. It goes through the newest stroke first,
  each from where the pen lifted to where it landed. The front starts slowly off the newest stroke's
  lift and slows into the oldest stroke's start. Each
  stroke takes a share of the time in proportion to its length. With Reduce Motion on, the ink
  brightens evenly instead. The 1.2 s is a wait, not a motion, so the motion setting does not
  scale it. Pressing again stops the wait, and the light fades over 0.2 s. The next lift starts the
  wait again, over all the pending ink. When the wait runs out, the ink joins the note: the note
  opens on it, or slides to it, and takes the keys at once, while the chord is still held. The light
  swells once and fades over 0.6 s.
  Under Reduce Motion both fades stay, as crossfades (`Settings.fadeScale`). The gel reaches out
  over the light's glow only while the light shows (`InkMarkLayer.reach`). A menu still open holds the
  note until the release, which closes the menu first, and logs `[live-ink] note waits for the release`
  with the menu's app. Strokes drawn after that are pending, and
  join the same note after their own wait. With 0 s, ink joins its note as the pen lifts.
- Letting go of the chord takes back only the pending ink, which fades as erased ink does. Ink that
  joined stays, and its note keeps the keys, or takes them back if a click elsewhere took them. Inking cut short, by sleep, a screen
  change, the stack or the annotator, takes back the pending ink too. Words heard while ink is
  pending wait for its note. When it is all taken back and no note is up, they go with it. A chord
  cut short by a key, as a window manager's ⌃⌥-arrow is, makes the pending ink join the note at
  once, and its light reaches the ink's start over 0.2 s. A pick, an answer's mark made the
  person's own, is pending as well. The answer's mark leaves the screen, and comes back if the
  pick is taken back. Once the pick joins, the answer's mark is gone for good. An erase is never
  taken back. Esc held cancels the whole hold, pending and joined ink both (`docs/live-ink-esc.md`).
  `[state] liveInk.held` counts the pending ink. `[live-ink] held ink joined the note` and `held
  ink taken back` log each end.
- Vignette picks the side the note hangs on, where a hand writes one (`LiveAnswerLayout.noteHang`):
  from an arrow's tail on the side away from its head, or off a loop's or a box's side, right first.
  The popover is a window of its own, so it may hang past the window's edge onto the rest of the
  visible screen. It keeps clear of the person's ink and notes, and may cover the window's text
  beside the ink, because a note away from its ink reads as being about something else. AppKit
  flips a popover whose side has no room, without knowing where the ink is, so Vignette chooses the
  side before the popover shows. Below or above its anchor, AppKit also slides the body sideways to
  keep the popover's window inside the visible frame. The window reaches 13 pt past the body
  (measured on macOS 15). `PopoverPlace.body` slides it the same way, so the layout knows where the
  body lands. A scene with no screen keeps the note inside its room, and there AppKit would not
  slide it, so the arrow moves along the ink's side to where the body fits (`PopoverPlace.hung`).
  Setup's live ink page uses this, and it plays a real note with no hand. The page hangs it through
  its stage's `LiveMarksLayer.hang` with `takingKeys: false`, so the setup window keeps the keys,
  gives it targets through `setSessions`, and `put`, `step(backward:)` and `send` fill in its words,
  step its target and ask. The note opens out
  of sight, placed from the ink alone. It moves, before it shows or as it slides to newer ink, once
  `LivePacket.Glance` gives the window's frame and text, about 20 ms after the capture (Vision's fast
  level, for where the lines are, not what they say), and shows after 0.8 s without it. The list of
  targets opens under the target, or beside the note when the screen has no room below, so it never
  covers the words. Beside the note it can cover some of the ink while it is open.
- With `liveInkSpeech` on, live ink listens while the person draws
  (`docs/live-ink-speech-input-2026-10-06.md`). Listening starts when the pointer field shows, so the chord on
  its way to a shortcut never turns the microphone on, and a press of the chord while it listens goes
  on with the same listening, so "this" and "that" in two strokes are one note. The first word heard
  opens the note by the pointer, unless ink is pending, and ink that joins moves it there (`docs/live-ink-voice.md`). A key typed in it ends
  listening and keeps the words; Esc, an ask and clearing drop them. Standing aside stops listening;
  the note keeps what it heard. Words already in the note when listening starts stay, and speech
  then adds nothing. `ListeningEnd`
  decides the end: listening stops 0.3 s after the chord is let go, and never past 60 s; words heard
  by then wait for the note. A release with no ink or note keeps that tail; its words open the note by the pointer. With `liveInkSendWhenQuiet` and ink, the final words are sent as Return sends them. Speech is
  turned into words on the Mac only: `SpeechEngine.make` picks a `Transcriber`, and `AppleTranscriber` refuses to run without an on-device model
  rather than send audio to Apple. Only the Settings switch asks for the microphone and speech
  recognition. `[speech]` lines log listening, and `[state] liveInk.listening`
  says whether it is.
- Every ask's picture numbers the person's strokes in the order drawn, with a badge beside each
  (`LivePacket.numbers`), and the responder's ink carries the same `n`. A spoken note sent as it was
  said gets `[n]` after the word said as stroke `n` was drawn (`SpokenNote.marked`, from
  `strokeTimes`), for the agent only; the note on screen keeps the person's words.
