# Live ink

Live ink is pinning comments on the screen, over any app, while a pair of modifiers is held, and
asking an agent about them (ADR 0043). This file says where each part of it lives and links its rules.

## Where the code is

The names in brackets are `// MARK:` sections.

| To change | Look in |
|---|---|
| The chord, inking, the overlays per screen and Space | `LiveInk+Inking.swift`, `LiveInk.swift` (Surfaces), `LiveInkOverlay.swift`, `LiveMarksLayer.swift` (the layers that draw the marks), `ModifierChord.swift`, `LiveListeningTap.swift` (hears modifiers and keys, drops none) |
| Inking over an open menu: the event tap, closing the menu before the note | `LiveInkTap.swift`, `LiveMenus.swift`, `LiveInk+Inking.swift` |
| A press on the screen: placing a pin, drawing an area, what a click lands on (`docs/live-ink-pins.md`) | `LivePinPress.swift`, `LiveInk+Pins.swift`, `LiveInk+Hits.swift` |
| Which pins are unsent, their words, the pin the field is on, what Return does | `LivePins.swift`, `LiveInk+Pins.swift`, `LiveInk+PinsInSight.swift` (which of them the person can see), `LiveInk+WaitingComments.swift` (those out of sight, in the menu bar icon's count and menu), `LiveInk+PastEdge.swift` (one past an edge, while its field is open) |
| How ink looks, its settling onto its shape, and its colour fading as what is behind it changes | `LiveInkHand.swift`, `LiveInkHand+WarmUp.swift`, `InkStroke.swift`, `InkSettle.swift`, `InkColourFade.swift` |
| A person's pin: its place, how it looks, its edge's colour (`docs/live-ink-pins.md`) | `LivePin.swift`, `LivePinLayer.swift`, `EditorPins.swift`, `PinGel.swift`, `PinGelPieces.swift` and `PinGelSheet.swift` (its picture, in pieces) |
| The display dimming round the boxes a person draws (`docs/live-ink-veil.md`) | `LiveInk+Veil.swift` (when), `LiveVeilAppWatch.swift` (the person turning to another app), `LiveVeilScreenshotWatch.swift` (a macOS screenshot starting), `LiveVeil.swift`, `LiveVeilOpening.swift` (what is clear), `LiveVeilPicture.swift`, `LiveVeilDrawing.swift` |
| How an agent's shapes look | `LiveInkLight.swift` |
| The comment field, called the note in the code: opening, placing, sending, handing over to the conversation | `LiveInk+Note.swift`, `LiveInk.swift` (Asking), `LiveNotePopover.swift`, `LiveAnswerLayout+PinField.swift`, `WindowRemoval.swift` |
| The asks: each one's phase, their turns at the responder, which late callbacks they drop, the answer put back after a failure, and each mark's role and the answer it belongs to, which a mark that leaves loses | `LiveAsks.swift`, `LiveInk.swift` (Asking, Answering) |
| A note sent to a session: its card, its turn, its result card | `LiveInk.swift` (Asking), `LiveNoteCards.swift`, `LiveNoteCardWait.swift`, `LiveNoteCardGroups.swift` |
| Where an answer's marks and words go on a result card | `ResultCard.swift`, `LiveAnswer.swift` (`cardMarks`), `AgentMarks.swift` (`AgentMark.note`) |
| What an ask sends | `LivePacket.swift`, `LivePacket+Capture.swift` (a window captured, and the tooltip or menu over it), `LivePacket+Reading.swift` (the text in the picture), `LivePacket+Drawing.swift` (the pins drawn on it), `LivePacket+Message.swift` (the words) |
| Where a note's target starts: the recent pick, the page's checkout, Herdr's focus (`docs/live-ink-sessions.md`) | `DestinationChoice+LiveNote.swift`, `LiveInk+NoteStart.swift`, `LivePageServer.swift` |
| An `@` in the note, which picks its target (`docs/live-ink-note.md`) | `LiveNotePopover+AtSearch.swift`, `LiveNotePopover+WaitingReturn.swift`, `FieldAtSearch.swift`, `AtSearchHost.swift`, `AtSearch.swift`, `SessionMenu+OnScreen.swift` |
| Typing in the note from the click that opens it, and with the chord still held (`docs/live-ink-typing.md`) | `LiveKeyTap.swift`, `LiveFieldKeys.swift`, `LiveWaitingKeys.swift`, `LiveInk+KeyTap.swift`, `LiveNotePopover+Keys.swift` (`take`), `ModifierChord.swift` (`lastFieldKey`) |
| Speaking while the chord is held | `LiveInk+Listening.swift`, `SpokenTurns.swift` (which pin each word goes to), `LiveListening.swift`, `Microphone.swift`, `Transcriber.swift`, `AppleTranscriber.swift` |
| Claude and Codex on the screen (`docs/live-ink-responders.md`) | `LiveResponders.swift`, `LiveResponder.swift`, `ClaudeDriver.swift`, `CodexDriver.swift`, `CodexIsolation.swift`, `CodexSignIn.swift` |
| Esc: which step is next, the hotkey that holds it | `LiveEscape.swift`, `LiveInk+Escape.swift`, `HotKey.swift` |
| A comment's box under the hand: whose press it is, selecting, moving, resizing, what is sent after (`docs/live-ink-boxes.md`) | `LiveBoxTap.swift` (the event tap), `LiveBoxDrag.swift` (where the box goes), `LiveBoxHand.swift` (what is selected and held), `LiveInk+Box.swift`, `LiveBoxMotion.swift` and `LiveInk+BoxMotion.swift` (how it is drawn on its way, the arrow keys), `LivePacket+Moved.swift` (a picture drawn again with its pins moved) |
| Undo: which changes to an unsent comment are steps, taking one back, the hotkey that holds Z (`docs/live-ink-undo.md`) | `LiveCommentHistory.swift`, `LiveInk+Undo.swift`, `LiveInk+UndoKey.swift` |
| The answer: reading it, drawing it, steps | `LiveAnswer.swift`, `LiveInk.swift` (Answering) |
| The reply's popover, the conversation: its question, its row, its words, what it is laid over | `LiveReplyPopover.swift`, `LiveReplyView.swift`, `LiveMarksLayer.swift` (`showPopover`) |
| The thinking light on the pins, the note and a popover's rim (`docs/live-ink-thinking-light.md`) | `LivePinLight.swift`, `LiveThinkingLight.swift`, `LiveRimLight.swift`, `LiveMarksLayer+Finish.swift` (`think`) |
| Where the person's note, the reply, labels and pointing marks go | `LiveAnswerLayout.swift` (Pointing, Notes) |
| The agent pulling focus: rack focus, the tour, the loupe | `LiveFocus.swift`, `LiveInk+Focus.swift` |
| The answer's ×, its buttons and Reply's field, pointing at an action | `LiveInk+Actions.swift`, `LiveAnswerActions.swift`, `LiveDismissButton.swift` |
| Marks staying on their window: moving with it, covered by windows in front, fading as it minimises | `LiveWindows.swift`, `LiveWindows+Tick.swift` (following the window), `LiveWindows+Cover.swift` (which unsent pins other windows hide), `LiveWindows+Edge.swift` (which are past an edge, and the nearest place that shows), `LiveWindows+Forward.swift` (bringing one of those windows forward), `LiveWindows+Marks.swift`, `LiveWindowOverlay.swift`, `LiveInk+HandOff.swift` (a pin going from the screen's overlay to its window's) |
| macOS's screenshot of one window passing over live ink's windows | `LiveScreenshotPick.swift` |
| The pointer while inking: the Comment cursor over any app | `LiveInkCursor.swift`, `LiveInk+Cursor.swift`, `EditorView+Cursor.swift` (its drawing), `PinPointerMarker.swift` (its marker) |
| The pointer's marker becoming a new pin's (`docs/live-ink-pins.md`) | `LiveInk+Marker.swift` (when), `PinLift.swift` (its springs), `LivePinLayer.swift` |
| Whether the person used a sent note's window during the turn, so its change may be theirs | `LiveNoteWindowUse.swift` (what counts), `LiveNoteWindowUseWatch.swift` (hears it) |
| Whether a session's turn changed what the pins were on | `LiveChange.swift`, `LiveNoteCards.swift` (`look(again:)`, which compares the notes on one window), `LiveNoteCards+Before.swift` (`before`) |

## Checking a change

`docs/live-ink-checks.md` has the unit tests and the script that opens the note.

## Rules

Live ink's rules are one file per topic. Read the ones for the part you change:

- `docs/live-ink-surfaces.md`: the overlays that hold the pins on each screen and Space, the marks on windows, the event tap that takes the pointer while inking, and inking over menus.
- `docs/live-ink-inking.md`: the chord, the pointer while it is held, and how ink and an agent's shapes are drawn.
- `docs/live-ink-pins.md`: a person's numbered pins on the live screen: placing them, what a click and Return do, and how they are drawn.
- `docs/live-ink-boxes.md`: an unsent comment's box as an object: whose press it is, selecting, moving and resizing it, and what is sent then.
- `docs/live-ink-veil.md`: the display dimming round the boxes a person draws: when it lifts, its window, and how it is drawn.
- `docs/live-ink-esc.md`: how Esc backs out of live ink, one step per press.
- `docs/live-ink-undo.md`: taking back a change to an unsent comment.
- `docs/live-ink-note.md`: the comment field on a pin: where it hangs, its target, how it is sent, and speaking into it.
- `docs/live-ink-typing.md`: typing in the field while the chord is held, and the tap on the keys that allows it.
- `docs/live-ink-sessions.md`: a note sent to an agent session: its card, its turn, the session's answer and the result card.
- `docs/live-ink-sent-pins.md`: a sent note's pins: their flight to its card, their wait there, how they leave, and Don't send.
- `docs/live-ink-asks.md`: asks to the responder, what an ask sends, Vignette's own words about an ask, and the debug commands and `[state]` keys for asks.
- `docs/live-ink-answers.md`: how an answer is read, streamed in and drawn, and how its focus mark pulls the eye.

`docs/live-ink-setup.md`, `docs/live-ink-responders.md`, `docs/live-ink-result-cards.md`,
`docs/live-ink-thinking-light.md` and `docs/live-ink-voice.md` have the rules of those parts.
