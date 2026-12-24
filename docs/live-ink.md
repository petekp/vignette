# Live ink

Live ink is drawing straight on the screen, over any app, while a pair of modifiers is held, and
asking an agent about what was drawn. This file says where each part of it lives and links its rules.
The dated `docs/live-ink-*.md` notes have the measurements.

## Releases

Live ink ships from main from 0.2.0 on. `docs/live-ink-release-plan-2026-10-24.md` has the
decisions and checks for that release.

## Where the code is

The names in brackets are `// MARK:` sections.

| To change | Look in |
|---|---|
| The chord, inking, the overlays per screen and Space | `LiveInk+Inking.swift`, `LiveInk.swift` (Surfaces), `LiveInkOverlay.swift`, `LiveMarksLayer.swift` (the layers that draw the marks), `ModifierChord.swift` |
| Inking over an open menu: the event tap, closing the menu before the note | `LiveInkTap.swift`, `LiveMenus.swift`, `LiveInk+Inking.swift` |
| What a stroke becomes, and erasing | `InkStroke.swift`, `LiveInk.swift` (Strokes) |
| How the person's ink looks, its settling onto its shape, and its colour fading as what is behind it changes | `LiveInkHand.swift`, `InkSettle.swift`, `InkColourFade.swift` |
| A person's pin: its place, how it looks, its edge's colour (`docs/live-ink-pins.md`) | `LivePin.swift`, `LivePinLayer.swift`, `EditorPins.swift`, `PinGel.swift`, `PinGelPieces.swift` (its picture, in pieces) |
| How an agent's shapes look | `LiveInkLight.swift` |
| The note: opening, placing, sending, handing over to the conversation | `LiveInk.swift` (Asking), `LiveNotePopover.swift`, `LiveAnswerLayout.noteHang`, `WindowRemoval.swift` |
| The wait before ink joins its note, the light along it, and taking pending ink back | `LiveInkHold.swift`, `LiveInk+Hold.swift`, `LiveInkHoldFill.swift` |
| The asks: each one's phase, their turns at the responder, which late callbacks they drop, the answer put back after a failure, and each mark's role and the answer it belongs to, which erasing takes away | `LiveAsks.swift`, `LiveInk.swift` (Asking, Answering) |
| A note sent to a session: its card, its turn, its result card | `LiveInk.swift` (Asking), `LiveNoteCards.swift`, `LiveNoteCardWait.swift`, `LiveNoteCardGroups.swift` |
| Where an answer's marks and words go on a result card | `ResultCard.swift`, `LiveAnswer.swift` (`cardMarks`), `AgentMarks.swift` (`AgentMark.note`) |
| What an ask sends | `LivePacket.swift`, `LivePacket+Reading.swift` (the text in the picture), `LivePacket+Drawing.swift` (the ink drawn on it) |
| Where a note's target starts: the recent pick, the page's checkout, Herdr's focus (`docs/live-ink-sessions.md`) | `DestinationChoice+LiveNote.swift`, `LiveInk+NoteStart.swift`, `LivePageServer.swift` |
| Typing in the note with the chord still held (`docs/live-ink-typing.md`) | `LiveKeyTap.swift`, `ModifierChord.swift` (`lastFieldKey`) |
| Speaking while drawing | `LiveInk+Listening.swift`, `LiveListening.swift`, `Microphone.swift`, `Transcriber.swift`, `AppleTranscriber.swift` |
| Claude and Codex on the screen (`docs/live-ink-responders.md`) | `LiveResponders.swift`, `LiveResponder.swift`, `ClaudeDriver.swift`, `CodexDriver.swift`, `CodexIsolation.swift`, `CodexSignIn.swift` |
| Esc: which step is next, the hotkey that holds it | `LiveEscape.swift`, `LiveInk+Escape.swift`, `HotKey.swift` |
| The answer: reading it, drawing it, steps | `LiveAnswer.swift`, `LiveInk.swift` (Answering) |
| The reply's popover, the conversation: its question, its row, its words, what it is laid over | `LiveReplyPopover.swift`, `LiveMarksLayer.swift` (`showPopover`) |
| The thinking light on the ink, the note and a popover's rim (`docs/live-ink-thinking-light.md`) | `LiveThinkingLight.swift`, `LiveRimLight.swift`, `LiveMarksLayer+Finish.swift` (`think`) |
| Where the person's note, the reply, labels and pointing marks go | `LiveAnswerLayout.swift` (Pointing, Notes) |
| The agent pulling focus: rack focus, the tour, the loupe | `LiveFocus.swift`, `LiveInk+Focus.swift` |
| The answer's ×, its buttons and Reply's field, pointing at an action | `LiveInk+Actions.swift`, `LiveAnswerActions.swift`, `LiveDismissButton.swift` |
| Marks staying on their window: moving with it, covered by windows in front, fading as it minimises | `LiveWindows.swift`, `LiveWindows+Tick.swift` (following the window), `LiveWindows+Marks.swift`, `LiveWindowOverlay.swift` |
| The pointer field (the lamp round the pointer) while inking | `PointerField.swift`, `PointerField.metal`, `LiveInk+PointerField.swift` |
| Whether a session's turn changed what the ink was on | `LiveChange.swift`, `LiveNoteCards.swift` (`look(again:)`, which compares the notes on one window), `LiveNoteCards+Before.swift` (`before`) |

## Checking a change

`docs/live-ink-checks.md` has the unit tests and the script that opens the note.

## Rules

Live ink's rules are one file per topic. Read the ones for the part you change:

- `docs/live-ink-surfaces.md`: the overlays that hold the ink on each screen and Space, the marks on windows, the event tap that takes the pointer while inking, and inking over menus.
- `docs/live-ink-inking.md`: the chord, the pointer field, and how the person's ink and an agent's shapes are drawn and erased.
- `docs/live-ink-pins.md`: a person's numbered pins on the live screen.
- `docs/live-ink-esc.md`: how Esc backs out of live ink, one step per press.
- `docs/live-ink-note.md`: the note that ink gets, where it hangs, speaking while drawing, and the numbers on the person's strokes.
- `docs/live-ink-typing.md`: typing in the note while the chord is held, and the tap on the keys that allows it.
- `docs/live-ink-sessions.md`: a note sent to an agent session: its card, its turn, the session's answer and the result card.
- `docs/live-ink-asks.md`: asks to the responder, what an ask sends, Vignette's own words about an ask, and the debug commands and `[state]` keys for asks.
- `docs/live-ink-answers.md`: how an answer is read, streamed in and drawn, and how its focus mark pulls the eye.

`docs/live-ink-setup.md`, `docs/live-ink-responders.md`, `docs/live-ink-result-cards.md`,
`docs/live-ink-thinking-light.md` and `docs/live-ink-voice.md` have the rules of those parts.
