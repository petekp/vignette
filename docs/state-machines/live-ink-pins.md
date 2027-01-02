# Live ink: the person's pins

A press on the live screen places a numbered pin, and the comment field moves between the pins until they
are sent. The rules are in `docs/live-ink-pins.md`. The chord and the inking lifecycle that let a press
reach this machine are in [live-ink-inking](live-ink-inking.md), and what becomes of a sent pin's ask in
[live-ink-asks](live-ink-asks.md).

### LivePinPress (explicit)

Owner: `LivePinPress.swift`, held as `LiveInk.press` and driven by `LiveInk+Pins.swift` (`pressed`, `dragged`, `released`, `cancelPress`). Tests: `LivePinsTests`.

One press of the pointer while inking.

**States**: none (`LiveInk.press` nil), click (`isDrag` false), drag (`isDrag` true, with `area`).

**Transitions**

| State | Event | Next state | Effects |
|---|---|---|---|
| none | press on the comment field | none | the field takes the keys; `holdUsesNote` |
| none | press on a reply | none | nothing |
| none | any other press | click | `prepareResponder`; `turnedAt` set |
| click, drag | a press, as the release before never came | click | `released()` for the old press first |
| click | a move past `dragDistance` | drag | the area is drawn on the screens' surfaces, above every window |
| drag | a move | drag | the area is drawn again on the screens it is on |
| click | release | none | opens an unsent pin, picks an answer's mark, does nothing on a sent pin, or places a point pin (`hit`) |
| drag | release | none | places an area pin, or a point pin when it is under `smallestRectangle` |
| click, drag | Esc, `stopInking` | none | `cancelPress`: the area goes, and no pin is placed |

**Invariants**

- A press is never both a click and an area: `isDrag` does not go back to false. Checked by: `LivePinsTests`.
- A press cut short places nothing. Checked by: `cancelPress`, nothing tests it.

**Late and concurrent answers**

- A release after the chord came up: `releaseWatch` is set, so `pointerActed(.released)` also ends the inking.
- A release the tap never saw: the 50 ms `watchRelease` ends the press once the chord is up, and the next press ends it while the chord is held.

### LiveVeil

Owner: `LiveVeil.swift`, held as `LiveInk.veil` and driven by `LiveInk+Veil.swift`, `LiveInk+Pins.swift`, `LiveInk+Note.swift`, `LiveInk+Listening.swift` and `LiveInk+Screens.swift`. Tests: `LiveVeilTests`. Rules: `docs/live-ink-veil.md`.

**States**: none (`shown` nil), up, lifting (`shown.lifting`). Beside it, `isHeldReady`: the chord is held, so empty panels stay.

**Transitions**

| State | Event | Next state | Effects |
|---|---|---|---|
| none, lifting | `show` for another pin | up | a new drawing fades in; one already lifting goes on lifting |
| up | `show` for another pin | up | the old drawing fades out as the new one comes in |
| up | `show` for its own pin | up | the opening moves at once. Once the pin is `placed`, the drawing fades to the strength the page has now |
| none, lifting | `show` for the pin it last lifted from (`lastLifted`) | unchanged | nothing, also in the middle of a drag |
| up | `rest` for its pin: the drag shrank back to less than a box | lifting | fades over `liveInkVeilLift`, and `lastLifted` stays as it was |
| lifting after `rest` | `show` for its own pin: the drag is a box again | up | the same drawing fades back in |
| up | `lift` for its pin or for any, or `lift(for:)` for a pin whose box it leaves clear | lifting | fades over `liveInkVeilLift` |
| up | `liftOnceAway` for its pin, as it is placed | unchanged | `appWatch` and `screenshotWatch` start, and end as the veil lifts or another comes in |
| up | another app comes to the front while `appWatch` runs (`isPersonTurning`) | lifting | as `lift` |
| up | a macOS screenshot that can pick a window starts while `screenshotWatch` runs | none | `goAtOnce`: no fade, and every panel closes, also while `isHeldReady` |
| lifting | the fade ends | none | the drawing goes, and an empty panel closes unless `isHeldReady` |
| any but none | the next state is none | none | `onGone`: the overlays over the veil sink (`LiveWindows.sinkFromVeil`) |
| up, lifting | its display goes or changes size, or the chord goes down on another Space | none | the panel closes with it |

**Invariants**

- One veil at most is up. Checked by: `shown` is one value; `LiveVeilTests`.
- A panel exists only while `isHeldReady` or while it holds a drawing. Checked by: `closeIdle`, nothing tests it.
- `onGone` runs only when no veil is up or fading, so not as one box's veil takes over from another's. Checked by: `LiveVeilTests`.
- A drawing is taken away only as the last fade it was given ends. Checked by: `LiveVeilDrawing.fade` runs `done` only while its own fade is the current one; `LiveVeilTests`.

### LivePins (explicit)

Owner: `LivePins.swift`, held as `LiveInk.pins` and driven by `LiveInk+Pins.swift`, `LiveInk+Note.swift`, `LiveInk+Listening.swift`, `LiveInk+Inking.swift` and `LiveInk+Screens.swift`. Tests: `LivePinsTests`, `LiveInkListeningTests`.

A pure value: the pins no ask has taken, the ones an ask took that are still on the screen, and the one the field is on.

**States**: `unsent` (each with `number`, `words`, `typed`, `taken`), `sent`, `open` (an unsent pin's id, or nil), `givenBack`, `sentNumbers`. Of one pin: unsent without words, unsent with words, sent, gone.

**Transitions**

| State | Event | Next state | Effects |
|---|---|---|---|
| gone | `place` | unsent without words, open | the next number; `taken` is the answer's mark a click picked |
| gone, no number left (`nextNumber` nil) | `place` | unchanged | `placePin` beeps before it gets here |
| unsent, out of sight | `comeBack` | unsent | the next number when another pin has its own by then; the words stay |
| unsent | `open(id)` | open | the pin it leaves keeps its words, or stays without any |
| unsent | `write`, `type` | with or without words | `type` also marks the words the person's, which speech no longer replaces |
| unsent without words, `typed` | `takeSpeech`: listening starts on it, or the field comes to it while listening | the same, not `typed` | what is said fills it; `SpokenTurns.forget` drops what was said on it before |
| open, with words | `pressReturn`, another pin has none | the other pin open | `.open` |
| open, with words | `pressReturn`, no pin is without words | all sent, none open | `.send(ids)` |
| open, without words | `pressReturn` | gone; the first without words, else the newest, open | `.open`, or `.close` with none left |
| unsent | `pressCommandReturn`, some pin has words | those with words sent, the rest gone | `.send(ids)` |
| open | `closeField` | with words: unsent, not open. Without: gone | `taken` comes back. One still owed its spoken words is kept in `LiveInk.undo.goneOwedWords` |
| gone, in `goneOwedWords` | its words arrive | unsent with them, not open, in `givenBack` | `bringBackPins`; `type` once its last words are in |
| open | `deleteOpenComment` | gone | `removeOpen`. One still owed its spoken words is kept in `LiveInk.undo.deletedOwedWords` |
| gone, in `deletedOwedWords` | its words arrive | gone | `LiveCommentHistory.hear` |
| gone | `undoLastChange` takes back its removal | unsent with its words, not open | `bringBack`; `taken` leaves the answer again. From `deletedOwedWords`, the words still to come go to it, and `type` follows the last |
| unsent with words | `undoLastChange` takes back a sitting | with the words before it | `type` |
| unsent with words | `undoLastChange` takes back its placing | gone | `drop`; `taken` comes back |
| unsent without words | `discardTakenByEsc` | gone | `taken` comes back |
| unsent, sent | `left`: it was cleared or finished, or its window closed and it is not in `staying(of:asking:owed:)` (unsent with words, open, owed its final words, or in an ask under way), or it stayed for words that never came (`keptForWords`) | gone | the field goes to the newest left, or closes; `taken` leaves its answer for good |
| unsent, sent | `forgetTaken`: its window closed and it stays | unchanged | `taken` leaves its answer for good |
| sent | `giveBack`: its ask was stopped | unsent with its words, the newest open | `takeBackPins` |
| sent | `giveBack`: its ask failed, or its × stopped it while the field could not open | unsent with its words, `open` unchanged | `takeBackPins`; the pin is in `givenBack` until the field opens on it |

Pins out of sight (`waitingPins`: on a minimized or covered window or another Space) are passed over by `pressReturn`, `pressCommandReturn`, `discardTakenByEsc`, `button`, `isAllSaid` and `nextNumber`, and by Undo. The ask that sends itself as the person stops talking (`sendSaidPins`) passes over those in `givenBack` as well, and words heard on them do not start it.

A pin out of sight that the person chose in the menu is `waiting.coming` until the field opens on it (`goTo`, `openComingComment`). Its window is asked forward (`asked`) once no words are still coming and the stack and the annotator are down, for which they have 1 s (`screenFreeBy`). 3 s after that it comes off a window that its app closed and keeps, and its field opens (`isAskingForWindow` while the app is asked, `windowDidNotCome`), or else it is dropped. It is dropped too when the pin is gone, `open` changed since, another app came forward, something still covers the pin or a hold begins. A pin past an edge is then `windows.atEdge`: drawn at the edge, with its own place kept, until `open` leaves it, it is sent, its window closes, or the person moves it (`showAtEdge`, `followEdge`, `stayWhereMoved`). Tests: `LiveInkWaitingTests`, `LiveInkKeptWindowTests`.

**Who owns a pin's words**

`LivePins` owns them from the first letter, in the pin's entry, first in `unsent` and then in `sent`. The copy on
the mark (`LivePin.words`) and the one in the ask's message are never read back. Three things end that:

1. The person takes the pin away: the trash in its note, Esc or Return on it once they emptied it, or clearing the screen.
2. Its ask is answered, or a session takes it. Its window closing then takes the pin.
3. An Undo takes back its placing.

Nothing else does. A window that closes, a display that goes and an ask that fails or is stopped leave the words
in their entry, so `staying(of:asking:owed:)` keeps the pins each ask under way was the first to be about
(`LiveAsks.askingFirst`). A pin in an ask under way belongs to that ask alone: a follow-up on another answer is not
about it (`LiveAsks.askedInk`).

The picture of what a pin is on goes with the pin in the same way. `LiveInk.prepared` has it until the pins are
sent, `LiveInk.captures` until their ask is answered, and `takeBackPicture` puts it back when the ask gives the pins
back. `LiveCapturedInk.isOf` decides whether a picture is of the pins being sent. There is one picture for all the
unsent pins, so a pin placed after another pin's window closed starts a new one, and the closed window's is lost.

**Invariants**

- `open` is nil or an unsent pin. Checked by: `open(_:)` and `go(to:)`; `LivePinsTests`.
- No two pins in sight have the same number, and a sent pin's number never changes. It is used again only once no other pin is in sight or sent. Checked by: `nextNumber`, `comeBack`; `LivePinsTests`.
- An empty pin is never sent. Checked by: `pressReturn`, `pressCommandReturn`; `LivePinsTests`.
- Every pin in `unsent` or `sent` has its mark on a surface or a window. Checked by: `remove` and `windowClosed` both reach `pinsLeft`; nothing tests it.
- A pin's words are on its mark only once it is sent. Checked by: `stamp`.
- Every new pin's words are in its ask's message, whether or not a picture shows the pin. Checked by: `LivePacket.named(in:new:)`, `sessionLine(pins:)`; `LivePacketPinsTests`.
- A pin with words leaves only by one of the three ends above. Checked by: `staying(of:asking:owed:)`, `LivePinsTests`; and `askedInk`, `LiveAsksTests+FollowUps`.
- A picture planned for some of the pins being sent is not used for all of them. Checked by: `LiveCapturedInk.isOf`; `LiveCapturedInkTests`.

**Late and concurrent answers**

- Words heard for a pin whose words the person deleted: `typed` keeps them off it, and `SpokenTurns.forget` does once it takes speech again. Checked by: `LiveInkListeningTests`.
- Words typed or said by the pointer, and then a pin with words clicked: they go after the pin's own (`showWords`). Checked by: `LiveInkListeningTests`, `LiveInkBoxTests`.
- A pin that left the screen as it was pressed: no field opens on it (`openField`), and its box is not selected. One that the last look took for covered opens, since the press landed on it. Checked by: `LiveInkBoxTests`.
- Text composed but not confirmed as the field moves to another pin: `keepWords` leaves it on its own pin, and `endComposing` keeps AppKit's report of it off the next. Checked by: `LiveInkListeningTests`.
- Words heard after the field moved: `SpokenTurns` gives each word to the pin the field was on when the word began. A turn starts at the press that placed or opened its pin, so words said before the field got there move to the new pin (`heard` in `showWords`).
- Esc after a pin is placed over a menu, before its field opens: `dropWaitingPin` takes that pin off, and a field up on another pin stays. It ends the wait too, so the menu stays open, also when the chord is let go after it (`menusStayOpen`).
- An answer that ended while a pin held its mark: `drop` puts the mark back only while `asks.isAnswer` still holds.
- Return while a pin it reaches (`LivePins.reached`) is owed its final words (`LiveInk.pinsOwedWords`): `returnForWords` keeps it, and `wordsCame` presses it again once they are in, at most 2 s later for each hold still getting its words. `typedInNote`, `fieldLeavesPin`, `letGoOfNotePanel` and `stopListening` drop it. Esc sets `takenBack`, so those words are not sent by themselves either. Checked by: `LiveInkReturnForWordsTests`.
- Return while the field has not moved to the newest pin yet, as a menu closes: `pressReturn` does nothing (`notePlace?.anchor == open`).

### LiveCommentHistory (explicit)

Owner: `LiveCommentHistory.swift`, held as `LiveInk.undo.history` and driven by `LiveInk+Undo.swift`. Tests: `LiveCommentHistoryTests`, `LiveInkUndoTests`. Rules: `docs/live-ink-undo.md`.

A pure value: the changes to unsent comments that an Undo can take back.

**States**: `steps`, oldest first, each with how its comments were before it; `settled`, each comment as its last step left it; `sitting`, the comment the field is on with the keys; `sent`, the pins an ask took.

**Transitions**

| State | Event, found by `record` | Next state | Effects |
|---|---|---|---|
| no sitting | the field has the keys on an unsent pin | sitting | — |
| sitting | its words change | sitting | `beforeDeleting` follows, but for a deletion |
| sitting | the field leaves its pin | no sitting | a step when the words differ from `settled` |
| sitting | the same, with its words deleted | no sitting | a step for what changed before the deletion, then one for the deletion |
| any | a pin's words change with no field on it | unchanged | `settled` follows; a first one makes the placing's step |
| any | pins with words are gone, unsent | unchanged | one step for all of them |
| any | `hear`: words came for a deleted comment | unchanged | its deletion's step takes them. Without words before, its placing and its deletion become steps |
| any | `moved`: the person moved or resized a comment's box | no sitting, when it was that comment's | a step for the words written before, then one with the box's old place, which counts only while the box can move |
| any | an ask takes a pin, or gives it back | unchanged | `sent`: its steps are passed over, or count again |
| a step that counts | `undo` | that step gone, but for its comments out of sight | `settled` is how the comments were before it, so applying it makes no step |

**Invariants**

- Taking back a step makes no step. Checked by: `LiveInkUndoTests`.
- A step holds only comments that had words. Checked by: `LiveCommentHistoryTests`.
- A sent comment is never taken for a deleted one, also once its steps went past the limit. Checked by: `LiveCommentHistoryTests`.
- An Undo changes no comment out of sight, nor brings one back there. Checked by: `LiveInkUndoTests`.
- The key is held only while a step counts, and no field is up or the selected box moved last. Checked by: `holdUndo`, nothing tests it.

### PinHandOff, a pin going from a surface to its window (implicit)

Owner: `LiveInk+HandOff.swift` (`PinHandOff`, `PinCrossing`, `handOff`, `follow`, `end`, `cancel`), `LiveMarksLayer.swift` (`handedOff`, `allButClear`). Tests: `LiveHandOffTests`.

Started by `placePin` for an area the drag drew, and by `pinOverMenus`. Only the drawing is in two places, as `docs/live-ink-surfaces.md` says.

**States**: `LiveInk.handOffs`, one per pin, with the refreshes `left` and then the `step` of its `PinCrossing`; per layer, `handedOff`.

**Transitions**

| State | Event | Next state | Effects |
|---|---|---|---|
| none | `handOff` | handing off | the surface keeps its level, its drawing goes under its other marks; the overlay's is `allButClear`, and from the third refresh `HeldPins` draws it, one pin a refresh in number order |
| handing off | a refresh | handing off | the surface's drawing moves with the window |
| handing off | the window moves before the seventh step | handing off | the surface's drawing is whole, the overlay's `allButClear`, and the six refreshes begin again |
| handing off | the window moves from the seventh step on | handing off | the overlay's drawing is whole, the surface's clear |
| handing off | a refresh, from the sixth after its overlay's drawing is due, once the marker has stopped growing (`PinLift`) | handing off | the overlay's drawing is a step stronger and the surface's fainter |
| handing off | the refresh after the twelfth step, or the pin shows no more (window away, set aside) | none | the overlay's drawing whole, the surface's taken off; `closeEmpty` |
| handing off | the pin is on no window (Esc, clear), or live ink turns off | none | the surface's drawing fades out |
| handing off | its window closed and the pin stays (`keepOnScreen`) | none | the surface takes its drawing back |

**Invariants**

- Every frame shows the pin. Meant by `CopyCrossing`, in which a commit that shows late is a step behind; only a film can check it.
- The pin counts once. Checked by: `marks` and `hit` never read the drawings.
