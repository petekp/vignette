# The editor and drawings: the view, drawings and rendering

This file continues [The editor and drawings: the core](editor-core.md), which has the area's introduction and terms.

### EditorView session (implicit)

Owner: `EditorView.swift`; the text view for a note being typed is `TypingField` (`EditorTextView.swift`). Tests: `EditorViewTests` (park, join, late-bitmap, typing tests).

The view owns the timers, the text view being typed, and the hand-over to the host. It runs `core.reduce` to completion before it runs any effect.

**States**: `core.isOpen`; `handOverTimer`; `restTimer`, `zoomMoving`; `typingField`; `lingering`; `settling: Tween?`; `heldKeys`; `heldArrows`; `textPress`; `revealPending`; `settingSize`; `placedPicture`. Together they make four phases:

- Closed: `core.isOpen == false`; after `park`, `picture.marks.isParked`. Bitmaps already on screen stay; none arrives.
- Open: `core.isOpen`.
- Typing: `typingField != nil`. It equals `core.typing != nil` after each effect run.
- Lingering: `lingering != nil`. The ended session's text view stays over its text until the text's bitmap is drawn or the text is gone (`settleLingering`). `settling != nil` while the tag springs to balanced lines (`settleLines`).

**Transitions**

| State | Event | Next state | Effects |
|---|---|---|---|
| any | `open` | Open | `stopTimers`, `heldArrows = []`, new `MarkLayers` through `picture.open`, core `.open`, `dropLingering`. If the core refuses: logs `[editor] error open-refused`, stays Closed. |
| Open | `park()` | Closed | Runs the core's non-hand-over effects, `refresh`, `picture.park()`; returns the drawing. Idempotent: returns nil when not open. |
| Closed after `park` | `clear()` | Closed, reset | No change if `core.isOpen`. Else `stopTimers`, `dropLingering`, `core = EditorCore()`, picture parked and reopened empty. |
| Open | `.beginTyping(id)` | Typing | New `TypingField` unless the id is the same; its text view becomes first responder. |
| Typing | `.endTyping` | Lingering | `typingField = nil` first, first responder back to the view, `lingering = field`. |
| Typing | text view resigns to another responder | Typing or Open | `onResign` sends `.typingEnded` only if `typingField === field`. |
| Lingering | text drawn or mark gone | Open | `dropLingering` (`onTextDrawn`, `refresh`). |
| Open | zoom or size step | Open | `pictureMoved` sets `zoomMoving`, re-arms `restTimer`, and re-hovers through `zoomChanged` (`pointerOverMovedPicture`: a move, or an exit once the pointer is off the view or over another window; none during a gesture or with a button down). At rest, `zoomCameToRest` only redraws texts. |
| Open | `applyTweaks` | Open | `.tweaksChanged` then `.rescaled`. Typing and lingering fields are restyled, with no check for a composition. ([editor-3](plausible-findings-run-to-toolbar.md#editor-3)) |
| Typing | Cmd+Z | Typing | `performKeyEquivalent` takes it before `typingKey`'s composition check; `walk` reaches `step`, which calls `field.undo.undo()` when `canUndo`. ([editor-4](plausible-findings-run-to-toolbar.md#editor-4)) |
| Typing | text view `onChange` | Typing | Sends `.typingChanged` with no check that the field is still `typingField`. ([editor-5](plausible-findings-run-to-toolbar.md#editor-5)) |

**Invariants**

- `typingField` mirrors `core.typing`. Checked by: nothing.
- `park` returns its drawing and never sends it through `onHandOver`. Checked by: `EditorViewTests.testParkAnswersAtOnceWithTheDrawingAndIgnoresInputAfterwards`.
- `join` returns its drawing and sends nothing through `onHandOver`. Checked by: `EditorViewTests.testAJoinAnswersWithTheDrawingAndHandsNothingOver`.

**Late and concurrent answers**

- A timer after `park`: `park` runs `.cancelTimer`; `timerFired` is dropped by `isOpen`; `zoomCameToRest` guards `isOpen`.
- `finishForHost` inside `park` may emit `.scheduleTimer`; the `.cancelTimer` that follows (`EditorCore.swift`) leaves no timer.
- Re-entrancy: text-view tracking inside `.passPressToText` runs timers in common run-loop modes. A nested `timerFired` cannot overlap a reduce, because `handle` finishes `core.reduce` before it runs effects.
- `onResign` of a field that already ended (`makeFirstResponder(self)` inside `.endTyping`): ignored by the identity guard.
- A composition owns every key but Cmd+Z: `typingKey` refuses while `hasMarkedText()`; `placeTypingField` does not restyle during one.
- `revealCaretSoon` reads `typingField` after the turn, so a session that ended gives no reveal.
- A late image decode: `setImage` has no guard of its own; `AnnotationController.open` drops it by comparing openings (`AnnotationController+Opening.swift`).

### MarkLayers text bitmap (implicit, one per text mark)

Owner: `MarkLayers.swift` and `MarkLayers+TextBitmaps.swift`; the editor's plan is `EditorPicture.plan` (`EditorLayers.swift`). Tests: `EditorViewTests.testABitmapThatArrivesAfterItsTextMovedIsNotShown`, `EditorViewTests.testNoBitmapIsShownAfterParkOrOnAnotherImage`, `CardMarksTests`.

Each text mark's words are drawn off the main thread into a bitmap and shown on a layer. The editor, cards and flights each own a plan of what to ask for.

**States**: per `Text` record (`MarkLayers+TextBitmaps.swift`): `drawn`, `detailDrawn` (what the layers show); `wantWhole`, `wantDetail` (what the plan asks for); `pending: (part, target)?` (one draw on its way); `wanted: Wanted` (what the queue may still draw); `slid`. Per layer: `isParked`.

**Transitions**

| State | Event | Next state | Effects |
|---|---|---|---|
| no `pending`, `want != drawn` | `show` calls `schedule` | `pending = (part, target)` | Draw queued on `queue`. |
| `pending` | queue turn | draw runs, or is skipped | Skipped when `wanted` no longer holds the target. Else a scaled copy of the bitmap on screen when only a smaller one is wanted, else a `recent` cache hit, else a full draw. |
| `pending` | draw arrives (`arrived`) | `pending = nil` | Dropped when parked, the record is gone, or the identity differs. Else the bitmap is stored only if `target == wantWhole` or `wantDetail`; then `update` and `schedule` the next. A draw that returned nil is recorded as drawn. ([editor-8](plausible-findings-run-to-toolbar.md#editor-8)) |
| any | `park` | parked | `isParked = true`, `wanted = []`, `pending = nil`. No bitmap arrives after. `show` is a no-op after. |
| any | `clear` | cleared | `park`, then all layers and records dropped. |
| mark renamed by a reload | `show` calls `renamed` | record under the new id | `pending = nil`, so the old draw's answer finds no record at `texts[old]` and is dropped. |
| a new text, or `drawn != wantWhole` | `take` (`show(adopting:)`, `adopt`) | `drawn` replaced | Another picture's bitmap of the same words, nearer the wanted scale, shows until its own arrives. |
| typing | `plan` | whole hidden | `wantWhole = nil` (`EditorLayers.swift`). A draw on its way is dropped in `arrived`, since its target is not `wantWhole`. |

**Invariants**

- A draw's bitmap is shown only if its text still wants exactly that target. Checked by: `EditorViewTests.testABitmapThatArrivesAfterItsTextMovedIsNotShown`, `testNoBitmapIsShownAfterParkOrOnAnotherImage`.
- `drawn != nil` implies the whole layer shows that target. Checked by: nothing; a failed draw breaks it. ([editor-8](plausible-findings-run-to-toolbar.md#editor-8))

### Drawings (implicit, per screenshot key)

Owner: `Drawings.swift` and `Drawings+AgentMarks.swift`; files in `DrawingStore.swift`. Tests: `DrawingStoreTests`, including `testALoadThatBeganBeforeAWriteDoesNotAnswer`.

`Drawings` is the one writer of a screenshot's stored drawing. A `ScreenshotKey` (see `docs/glossary.md`) names the screenshot.

**States**, per key: the stored file, which holds marks, pins or a stitch's piece numbers (`keys`), a message (`messages`), or both, on disk; `revisions[key]`; `changedAt[key]`; `restored[key]`; `sweepsFrom`; the editor's open drawing for that key (`open`, a weak `OpenDrawing`); loads in flight.

**Transitions**

| State | Event | Next state | Effects |
|---|---|---|---|
| any | `write(d)`, `d` not empty | stored | Refused when the screenshot file is gone. Else the file is written atomically, `keys.insert`, `revisions += 1`, `onChange(key, d)`. |
| any | `write(d)`, `d.isEmpty` | no file, or a file with no marks or pins | File removed when it holds no message and no `pieceNumbers`, else written with no marks or pins. With `pieceNumbers`: `keys.insert`, `revisions += 1`, `onChange(key, nil)`. Without: a key in `keys` leaves it, with `revisions += 1` and `onChange(key, nil)`; another key gets neither. |
| any | `handOver(d, message:, history:)` | stored with `message` and the editor's `history` | As `write`; a message keeps the file when `d` is empty, and `messages` follows it. Refused when the screenshot file is gone and `d` or the message holds anything. A failed write calls `onWriteFailed` only if the editor has let go of the drawing. |
| any | `keepMessage(words, for: d, history:)` | the file's marks as stored, its message `words`, the editor's `history` | `DrawingStore.writeMessage`, which ends the history at `d`'s marks and pins; while the stored ones lag them, a read drops the history. With no stored file, words go in one with no marks or pins; a file with no marks, pins, piece numbers or words is removed. `messages` follows, `changedAt` set; no `revisions` change and no `onChange`. Refused when the screenshot file is gone and `words` is not empty. |
| key in `keys` or `messages` | `remove` | no file | Only if `changedAt <= observedAt`. Removes the file, `changed(key, nil)`. |
| key in `keys` or `messages` | `sweep` | no file | Only with an inventory observed from `sweepsFrom` on that confirms absence, `changedAt <= observedAt`, and no `restored` entry. |
| key in `keys` or `messages`, or editor open | `rename(old, new)` | stored under `new` | Store rewrites under `new`, message included; then `open?.rekey`; `onChange(old, nil)`, `onChange(new, d)` when a drawing moved, stored or open. If the store throws, returns before `rekey`, and the open editor keeps the old key, so its later writes are refused. ([editor-2](plausible-findings-run-to-toolbar.md#editor-2)) Then `revisions[old] = nil`, which reads as 0 again. ([editor-9](plausible-findings-run-to-toolbar.md#editor-9)) |
| editor open for key | `add` | stored, open drawing joined | `open.join` takes the marks and `AgentPin.Join`. The same pin changes supply the drawing and undo step. A refused write throws `writeFailed`. |
| no editor | `add` | stored, its history one step longer | Read the stored drawing (or a new one) and its history, append the marks, take the pins (`Drawing.taking`), record one `agentMarks` step holding both, `write(.., history:, "built")`. Checked by: `testAgentsMarksJoinTheStoredDrawing`. |
| any | `load(keys)` | — | Records `revisions` now; reads on `loads`; on the main thread, drops each key whose revision changed. |
| any | `restore(saved)`, for an Undo bringing the file back | stored ahead of its file | Writes without the file there and sets `restored[key]`; nothing when a file has the name. |
| stored ahead of its file | `settle(saved, cameBack:)` | stored or removed | Came back: written now if `restore` could not. Did not: removed unless changed since. |
| any | `name(sender, of:, on:)`, the session list naming a session | stored | Names that session's comments in the drawing and history, the editor's when open; writes nothing when none changed. |
| any | `installReply`, an agent's reply | stored | Keeps a stored drawing with as many marks and pins as the reply, and fails on another count; with none, builds and writes one. |

**Invariants**

- `keys` mirrors the files with marks, pins or piece numbers that this build can read, and `messages` those with a message: the launch scan, then every write and remove. Checked by: `DrawingFileTests.testKeysListTheDrawingsThisBuildCanRead`, `testAMessageIsKeptBesideTheMarksAndWithoutThem`, `DrawingMessageTests.testAMessageFollowsARenameAndGoesWithItsScreenshot`.
- The open editor's drawing wins over the stored one for `current(of:)`. Checked by: `testTheDrawingNowIsTheOpenOneOverTheStoredOne`.
- A load never answers older than a write. Checked by: `testALoadThatBeganBeforeAWriteDoesNotAnswer`.
- A rename moves the stored file and the open drawing. Checked by: `testARenamedScreenshotKeepsItsDrawingUnderTheNewKey`, `testTheOpenDrawingFollowsARenameAndItsLaterWritesLandUnderTheNewKey`. A failing store is not tested. ([editor-2](plausible-findings-run-to-toolbar.md#editor-2))
- One write per agent push. Checked by: `testAPushToTheOpenDrawingWritesWhatTheJoinAnswersOnce`.
- A file from a newer build is never written or removed (`DrawingStore.swift`). Checked by: `testANewerVersionIsReadAsNoDrawingAndNeverOverwritten`.
- A read never moves a file; only the launch scan does (`DrawingStore.swift`). Checked by: `testAFileThatDoesNotParseIsSetAsideByTheLaunchScanOnly`.
- `rename` calls `onChange(new, drawing)` with the editor's live drawing while the file holds the stored one until the next hand-over. Checked by: nothing.

### Rendering and clipboard promise (implicit)

Owner: `RenderingQueue.swift`, `PendingRendering`, `Clipboard.swift`, `RenderingProvider` (`Clipboard.swift`), `DragItems.swift`. Tests: `RenderingPromiseTests`, for the promised item, a copy of several cards, a drag's file made from kept bytes and the order of the renderings waiting (`WaitingRenderings`).

Done, Cmd+C, Copy on a card and a card drag render a drawing to a PNG on one serial queue, with its pins' comments listed beside the picture (`Rendering.Layout.withComments`). The clipboard holds a promise of the PNG until the rendering finishes. A card drag renders its PNG before the drag, from the hover or the press, and writes only the file when the drag begins.

**States**

- `PendingRendering`: pending, then finished(output) once. `finish` is idempotent (`RenderingQueue.swift`). `wait(timeout:)`, `isDone` and `whenDone` read it.
- `Clipboard.copyDrawings` pairs each screenshot with its original file or a rendering and the open pins’ words. `RenderingQueue.batch` adds the jobs together under `lock`, one block per job. Each block takes the next waiting job. The newest `first` batch runs ahead of older batches, then `inTurn` jobs run in request order. Each batch keeps its own order.
- Clipboard: `copy` clears the pasteboard, writes one item per card (every path and its pins' words as text on the first now; a card without a drawing's file URL, and the first card's image when it has no drawing, now; each rendering's PNG, TIFF and file URL promised), and records `changeCount`.
- `DragItems`: `kept`, the PNGs rendered for drags, newest last, finished or not, each under its key (screenshot, drawing, text style, mark style); `ahead`, the one rendering `prepare` started that has not finished; `wanted`, the first 3 cards with drawings that `prepare` named last (`preparedAhead`). `StackModel.prepareDrag` names the hovered or pressed card first, then the rest of the selection a drag from it carries.

**Transitions**

| State | Event | Next state | Effects |
|---|---|---|---|
| any | `copyDrawings` | queued ahead | Done, Cmd+C with nothing selected and Copy on a card submit one `first` batch per copy. Files without a drawing and those with only resolved pins keep their place without a rendering. |
| any | `render(.inTurn)` | queued behind | Drag and Send run in request order. A Send with pins can yield to Copy after encoding its base. It resumes from the base PNG. |
| any | `resultURL` fails | finished (failed) | Finishes at once without queuing (`RenderingQueue.swift`). |
| no `ahead`, or `ahead` finished | `prepare(cards)` (hover or press on a card) | `ahead` = the first wanted key not kept | Renders that key's PNG in turn and keeps it. Nothing when every wanted key is kept. |
| `ahead` pending | `prepare(cards)` | `ahead` unchanged | Only `wanted` changes. When `ahead` finishes, `trim` runs and the next wanted key starts. |
| any | drag begins (`items(for:)`) | file pending | Takes the kept PNG for each card's key, or renders one in turn (every card past the first 3 with drawings in a selection), and calls `file(from:beside:)`, which names the file now and writes it on its own queue once the PNG exists (`RenderingQueue.swift`). A kept PNG that failed is rendered again. |
| kept over 32 MB | `trim` (after `prepare` and each rendering) | oldest finished entries dropped | Pending entries and the wanted keys' entries stay, so a wanted PNG is never dropped and rendered again. |
| pending | job runs | finished | Reads the screenshot file now, so a trash or rename before this fails as `unreadableImage`; the card says Not copied. |
| clipboard promised | paste before finish | waits | `RenderingProvider` waits up to 5 s on the main thread (`Clipboard.swift`); gives nothing if the rendering failed. |
| clipboard promised | rendering fails | clipboard cleared, or kept | Cleared only if `changeCount` is unchanged (`Clipboard.swift`). |
| dragged item | rendering fails | path text stays | Only logged ("the drop gets no image for it", `DragItems.swift`). The string set at `Clipboard.swift` stays on the item. ([editor-6](plausible-findings-run-to-toolbar.md#editor-6)) |
| Copy on a card | every rendering done | answered | `finishCopyAnnotated` logs `[copy-annotated] ok files=…` and the cards say Copied, or it logs an error line and each failed card says Not copied. The clipboard was written at the press. |

**Invariants**

- The later of Done's and Cmd+C's clipboards wins; the earlier one's failure does not clear the later (guard `Clipboard.swift`). Checked by: nothing.
- `finishCopyAnnotated` runs once every rendering of a Copy on a card is done, whatever order they finish in (`PendingRendering.whenAllDone`), so its `wait(timeout: 0)` on each finds an output. Checked by: nothing.

**Late and concurrent answers**

- A paste before the rendering finishes: waits, `Clipboard.swift`. Each answer logs `[clipboard] gave` or `[drag] gave` with how long the main thread waited.
- A drop target that asks during the drag: answers from the kept PNG when it was ready (`[drag] cards=… ready=…`), else waits as a paste does.

### DragSourceView press (implicit)

Owner: `DragSourceView.swift`, with `StackModel.drag(_:_:)` (`StackModel.swift`). Tests: none.

**States**: `downPoint`, `dragging`, `drag` (the drag image and where it began); in the model, `pressedCard` and `draggedCard`.

**Transitions**

| State | Event | Next state | Effects |
|---|---|---|---|
| any | mouse down | `downPoint` set, `dragging = false` | `onPress(true)`. |
| pressed | drag past 5 pt, no items | `dragging = true` | `onPress(false)`. |
| pressed | drag past 5 pt | `dragging = true`, `draggedCard` set, `pressedCard` cleared | `items()` (writes the files from kept PNGs), `onDrag(.began)`, begins a drag session. The card keeps the press scale while it is dragged. |
| pressed, not dragging | mouse up | idle | `onPress(false)`, `onClick()`. |
| dragging | mouse up | `dragging` stays true | Swallowed by the session. |
| dragging | session ends | `draggedCard` cleared | `onDrag(.ended(pointerOnCard:))`: the card springs back from the press scale. The hover is cleared when the pointer is off the card and the hover is not held. A drop that took the card pours its picture into the release point (`DropLanding`). |

**Invariants**

- `dragging` is reset only by the next mouse down. Checked by: nothing.
