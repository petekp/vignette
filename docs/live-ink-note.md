# Live ink: the note

The comment field on a person's pin, which the code calls the note (`LiveNotePopover`): where it hangs, its target, how it is sent, and speaking into it. Which pin it is on, and what Return and a click do, are in `docs/live-ink-pins.md`. The rest of live ink's rules, and which file owns which part, are in `docs/live-ink.md`.

- There is one field for all the unsent pins, a popover (`docs/rules/comment-popovers.md`). It opens on a pin as the pin is placed, with
  the keys, while the chord is still held. Placing or clicking another pin keeps its words on the pin it
  leaves, shows the other's, keeps its target, and slides it on a spring, as a reply slides between stops.
  The field leaves when its pins are sent, when Esc closes it, when the last unsent
  pin goes, or when live ink is turned off. While the stack or
  the annotator holds the screen, the note hides and lets go of the keys (`LiveNotePopover.standAside`).
  It comes back as it was, without the keys, once they are gone (`LiveInk.bringNoteBack`). That is
  checked before each wait of the main run loop, as Esc's hotkey is. A click elsewhere takes the keys and leaves the
  note where it hangs, inactive: its glass cross-fades to how macOS draws a window that is not key (`HangingPopover.fadeLook`), the caret
  goes, the words dim to 55% and the ↩ fades, since Return does nothing until the note has the keys
  again. A press on it, with the chord held or not, or the chord let go, gives them back with the caret where it was, and so does a launcher that took them as it closes
  (`docs/live-ink-esc.md`). The
  list of targets is read again, so a session started meanwhile is there; a target picked by hand
  stays (`DestinationChoice`). A chord cut short by a key, as a window manager's ⌃⌥-arrow is
  (`HeldChord.Change.interrupted`), gives the note the keys only when the hold
  placed or opened a pin. While the note has the keys, what is typed under the chord is its words (`docs/live-ink-typing.md`). The note hangs
  from a view of the overlay that draws its pin (`LiveMarksLayer.hang`), as a reply does, so it
  moves with that pin's window, the windows in front of it cover it, it stays on its Space, and it
  fades as the pin fades with a minimised window (`LiveNotePopover.follow`). The note and the reply
  are both a `HangingPopover`, which owns where a popover hangs: its host view, edge and mark, the
  slide, the fade with its mark, and showing it again when its window comes back. It follows the system's
  appearance. Its views and its popover are made ahead (`NoteAhead.makeReady`), as live ink turns on and 1 s after
  each field opens, so the first pin does not also load their fonts. It starts with the last comment's prompt and target (`NoteAhead.last`). Its first glass takes 10 ms, so it is shown
  a turn after the Comment cursor (`ui.liveInkFieldDelay`), but not in a hold's first 0.15 s (`NoteAhead.earliest`), out of sight and passing the pointer through, and it only
  grows out of the pin. A press before then opens a field that was not shown ahead, since showing it as the keys go down
  would hold up a quick press. Its field refuses the keys until the comment takes it (`NoteAhead.take`). `stopInking` hides it, so every end of the hold does. Its window is a non-activating panel, so its field takes the keys while the app the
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
  Down does. Return in a note by the pointer asks about the window under it. A follow-up from an answer's button or its Reply field is about what its ask was
  about, never the unsent pins, and the note stays with its words. ⌘⌫ deletes the typed line, as in any text field. Its target starts on a session chosen lately, the session building the page, or a
  responder (`docs/live-ink-sessions.md` says which), and lists the sessions Send lists after the
  responders. Tab picks the next target in that list and
  Shift+Tab the one before, round from either end, without opening it. Down opens it. At the row's end is the trash
  (`NoteTrash`), while the note hangs from an unsent pin, with words or without. One click takes the comment away with its
  words, with no question, because Undo brings it back (`LiveInk.deleteOpenComment`). While VoiceOver runs Undo has no key, so the first press
  only has VoiceOver say "Press again to delete this comment", and a second within five seconds deletes it. The later clicks of a double or triple click are not one, nor are a held key's repeats. Space held on the button reaches no app (`LiveHeldKey`). It keeps its place there and the ↩ is to its left, so it never moves under
  the pointer as the ↩ changes its words. Both are symbols (`NoteLayout.icon`), about as high as each other with lines as thick,
  and of one strength at rest with the words before the ↩. The trash stands apart (`NoteLayout.trashGap`), and only it is a button and strengthens under the pointer. For as long as a double click takes after the note came up, grew or moved, a press
  where the pointer already rested does nothing, nor does the second of a double click: both were meant for what the button came over. The second click of a double click that deleted goes nowhere (`SecondClickPanel`), since the app under the note would take it. Sending settles the note into the look of
  the conversation over 0.18 s (`NoteContent.settle`): the target's button loses its
  chevron, its label greys, the ↩ and the trash fade and the rim light starts. The conversation, the reply's
  popover, then comes up over it at the same size with the same pixels, and the note goes three
  display refreshes later (`LiveNotePopover.handOver`, `WindowRemoval`). The note's alpha drops to
  0 in the commit that shows the conversation, because two glass popovers over each other darken for
  the frame they share. On the screen the person's words stay in a popover and never turn into a
  drawn note; a card still draws them as a note tag.
- A note sent to a session has no conversation to hand over to (`LiveInk+NoteHandover.swift`). It shrinks back into its
  pin at Return, ahead of its pins, which fly to their card once it is gone (`PopoverMotion.leavingPace`, `clearTime`,
  `docs/live-ink-sessions.md`). With no pins to fly it stays as it was, and settles only when the session has not taken it within 0.5 s
  (`LiveNotePopover.quickSend`), and its glass keeps the look it had with the keys until then, so that a quick send changes nothing before it leaves. When the send is refused, the
  conversation takes the note's place first, and then says why under the words.
- An `@` typed where a word would start lists the sessions and picks the target by name, by the rules of the
  message field's `@` (`docs/rules/session-search.md`, `FieldAtSearch`; Pete, 2026-12-24: "the behavior we adde to
  the annotator prompt input"). In a comment these differ (`LiveNotePopover+AtSearch.swift`):
  - The agents that can answer on the screen are listed too, first, under "On the screen". Only their names find
    them, so "@screen" does not. "@claude" and Return goes to the Claude on the screen, unless a session called
    Claude is the target.
  - The list opens under the whole comment, or over it when the screen has no room below, so it never covers the
    words. It can cover pins.
  - When the field loses the keys or goes to another pin, the list closes: an `@` alone goes, a session named in
    full is picked, and other words stay on the pin they were typed on (`leavePickingNamed`).
  - A comment can open before its sessions are listed, and the agents answer one by one. Until all have, a Return or
    ⌘Return waits for them, up to 3 s, and the keys after it wait behind it (`WaitingReturn`). It does not wait when an
    arrow chose the row. Once all have, it does what Return does with a full list, and those keys follow in order.
    With no session found it beeps, the letters after it go into the comment, and no Return or Tab among them counts.
    It beeps too when the row highlighted at Return has closed, or the full list has a better match whose whole title
    is not the words. After 3 s it picks only the row that was highlighted at Return, or that an arrow chose since. A
    comment waits out the 3 s once: from then on what is listed counts as the whole list.
  - Until all have answered, a space does not end the search, so "@lead inbox" can wait too, and a title with more words
    after it picks nothing, since "Lead inbox" may be listed after "Lead". When the field or the caret leaves the words
    first, it is picked from what is listed. Return picks a row that was highlighted before all had answered.
  - While a Return waits, Esc takes the `@` back with everything typed after it. Up and Down move the highlight, and
    right after the Return, with a row listed, they take it back, so the next Return picks and does not send. When the
    field or the caret leaves the words, the row highlighted at Return is picked, and nothing is sent. The comment
    keeps the letters typed after the Return, except those typed after a held Return that sends.
  - Up does nothing new with no list open. Down then opens the list of targets, Tab and Shift+Tab step the target, and
    with the list open Shift+Tab closes it and steps.
  - A pick counts as a target picked by hand, and holds for every unsent pin.
- The field hangs beside its pin's teardrop, right of it first, then left, above and below
  (`LiveAnswerLayout.fieldHang`). It keeps clear of every pin, of its pin's own area, of the answers on the
  screen and of the cards in Vignette's own stack (`LiveInk.cardFrames`). It may cover the window's text,
  because a field away from its pin reads as being about something else.
  The popover is a window of its own, so it may hang past the window's edge onto the rest of the
  visible screen. Its side is chosen before it shows. Below or above its anchor, the body slides sideways to stay on
  the visible screen (`PopoverPlace.body`), so the layout knows where it lands. While the window moves or changes size, the comment and a reply keep to the screen their pin is on
  (`HangingPopover.keepOnScreen`, `PopoverPlace.side`). Each slides along its side, and fades over to another side
  when its own has no room, or when its arrow comes within 28 pt of its corner.
  It goes back once its first side has 24 pt to spare, so it does not go back and forth. When the pin is off
  every screen, it goes along with its window.
  The comment and a reply go out of sight whole while a sheet, list, popover or menu of the window's app lies over any part of them, since
  macOS draws their glass and their shadow, and a cut would show in both (`HangingPopover.hide`). They fade out, but go at once where that window came in front of
  them, as fading would show them over it first. A comment in use stays:
  one that has the keys, has its menu open or takes down what the person says, and a reply while the person types in the
  field under it. Each comes back, with its words and caret, 0.5 s after that window has gone and after the last key in that app, so a
  list of suggestions that closes between two letters does not bring it back. A scene with no screen keeps the note inside its room, and there the
  body does not slide, so the arrow moves along the mark's side to where the body fits (`PopoverPlace.hung`).
  Setup's live ink page uses this, and it plays a real note with no hand, hung from its pin by
  `LiveAnswerLayout.fieldHang`. The page hangs it through
  its stage's `LiveMarksLayer.hang` with `takingKeys: false`, so the setup window keeps the keys,
  gives it targets through `setSessions`, and `put`, `step(backward:)` and `send` fill in its words,
  step its target and ask. The field shows
  at once and stays where it opened. The pin's capture starts as the pin is placed, and its first reading of the window,
  `LivePacket.Glance`, only tells the field's target which page and app the pin is on
  (`LiveInk.learnWindow`). The list of
  targets opens under the target, or beside the note when the screen has no room below, so it never
  covers the words. Beside the note it can cover some of the pins while it is open.
- With `liveInkSpeech` on, live ink listens while the chord is held. Listening starts when the pointer becomes the Comment cursor, so the chord on
  its way to a shortcut never turns the microphone on, and a press of the chord while it listens goes
  on with the same listening. A hold begun while the one before still gets its final words listens at once, on its own
  (`LiveInk.listenings`, `LiveInkQuickHoldsTests`). Only one recognition runs at a time: the later hold's sound is kept from
  its start (`KeptSound`, at most 512 KB a hold), and its words show once the earlier ones are in, at most 2 s later for each hold before it. With
  four holds still getting their words, a further one is not heard. A later hold on a comment that is still getting words adds to
  it. Each word goes to the pin the field was on when the word began
  (`SpokenTurns`, `SpokenTurnsTests`), so "this" and "that" said on two pins are two comments. A turn starts
  at the press that placed or opened the pin, or at Return. The first word heard before any pin opens the note by the
  pointer, and the first pin takes its words (`docs/live-ink-voice.md`). A key typed in the field ends listening
  and keeps the words, and so does the first text an input method or a dead key composes there, before it is confirmed
  (`LiveNotePopover+Composing.swift`). AppKit reports no change to the field for composed text, only a new selection.
  Nothing Vignette draws ends the composition or changes its look. When listening next starts with no words in the field, as after an `@` picked a session or
  the words were deleted, what is said fills it (`LiveInk.turnSpeech`). Words said there before and deleted stay
  gone. An `@` still being searched is words. Placing or opening another pin with the chord held listens again
  (`LiveInk.listenForNextPin`). So does an `@` pick that leaves the field without words with the chord held
  (`LiveInk.pickedInNote`), by Return, Tab or a click, by a Return that waited for the sessions, and by the caret leaving a name typed in full.
  ⌘Return picks and sends, so it does not. That listening ends when the field closes, though the chord is held, or when the picked pin goes. Esc in the note by the pointer, an ask by the pointer and clearing drop what was heard. Esc on a pin with the chord up, an ask about pins and standing aside
  stop listening, and the unsent pins still get their final words, which send nothing by themselves (`LiveInk.stopListening`). In a hold,
  Esc on a pin and an ask leave the microphone on for the next pin (`LiveInk.stopListeningInField`). A pin that already has words when the field opens on it keeps them, and speech
  adds nothing to them. `ListeningEnd`
  decides the end: listening stops 0.3 s after the chord is let go, and never past 60 s; words heard
  by then wait for the note. A release with no pin or note keeps that tail; its words open the note by the pointer. With `liveInkSendWhenQuiet`, the pins are sent once every hold has its words, when some words went to a pin, every pin in sight has words and none holds typed ones. Speech is
  turned into words on the Mac only: `SpeechEngine.make` picks a `Transcriber`, and `AppleTranscriber` refuses to run without an on-device model
  rather than send audio to Apple. Only the Settings switch asks for the microphone and speech
  recognition. `[speech]` lines log listening, and `[state] liveInk.listening`
  says whether it is.
- An ask's picture shows each pin as a teardrop with its number and its area's outline. The numbers in the
  ask's `pins` and in the words on a session's card are the same ones (`docs/live-ink-asks.md`).
