# The corner and the stack: the stack

This file continues [The corner and the stack: the corner](corner.md), which has the area's introduction and terms.

### Stack selection, focus and hover (implicit)

Owner: `StackModel.swift`. Tests: `StackModelTests.testSelectionNumbersCountInTheOrderTheCardsWereSelected`, `testPickingACardAgainPutsItLast`, `testSelectionChangesReportWhatJoinedInOrderAndWhatLeft`, `testWhenTheFocusedCardLeavesTheNewestTakesTheFocus`. Nothing tests the hover.

Which card keys act on, which card the pointer is over, and which cards are selected. Keys act on the selection, else on `model.focused`.

**States**: `selection` (ordered ids), `focused` (`StackModel.swift`, the keyboard ring), `hoveredCard` (`didSet` calls `onHover`), `holdsHover` (hover frozen while the column moves), `pressedCard`; controller timer `hoverHold` (`+Scroll`).

**Transitions**

| State | Event | Next state | Effects |
|---|---|---|---|
| keyed stack | `toggle`, `moveFocus`, Cmd+A, Esc (`handleKey`) | selection or `focused` change | — |
| not `holdsHover` | `CardView.onHover` (`CardView.swift`) | `hoveredCard` set | `onHover` closure sets `focused` only when `keys.isKeyed` |
| `holdsHover` | `CardView.onHover` | — | — (ignored) |
| `focused == nil` | `takeKeys(.current)` | `focused = hoveredCard ?? cards.first` | — |
| card exists | `takeKeys(.card(id))` | `focused = id` | — |
| any | `releaseKeys` | `focused = nil` | — |
| any | `present` | `focused`, `hoveredCard` (unless kept), selection, `entranceRanks` cleared | — |
| any | `StackModel.removeCards`, which `remove(_:)`, `removeOverflow`, the stitch and the slide-out all call | `focused` moves to the newest card if its card left; `remove(_:)` also filters the selection, `removeOverflow` deselects the card it drops; `hoveredCard` untouched, except by `holdGaps` (a Delete's peel), which clears it and `pressedCard` before it calls this | — |
| any | wheel `scroll`, `closeGaps` → `holdHover` | `holdsHover = true`; only a later end replaces the timer | `closeGaps`: `hoverAtRest` too |
| `hoverHold` fires | `hoverAtRest` | `holdsHover = false` | if `visible`, hover = the card under the pointer now; after Shift's hold, a `focused` card the keys chose stays focused |

**Invariants**

- `focused` and `hoveredCard` name a card in `cards`. For `focused`, checked by `StackModelTests.testWhenTheFocusedCardLeavesTheNewestTakesTheFocus`. For `hoveredCard`, checked by nothing: `removeCards` does not clear it.

**Late and concurrent answers**

- A hover exit while the hover is held is ignored; `hoverAtRest` corrects the hover when the timer fires.

### Stitch converge (implicit)

Owner: `ThumbnailController.stitched`. Tests: none.

Flies the pieces of a stitch into one new card while the finished image fades in. The flights themselves belong to `TransitionLayer`.

**States**: `model.forming` (`StackModel.swift`, cards whose slot is held and drawn empty), `stitchGeneration`, the result card at `cards[0]`.

**Transitions**

| State | Event | Next state | Effects |
|---|---|---|---|
| `visible`, `isStack`, `!run.isActive`, 2+ pieces, all in the column | `stitched` | `forming` = pieces + result; pieces removed; result inserted at 0; selection cleared; `focused` cleared if a piece | `flights.converge` |
| any other | `stitched` | — | refused |
| converging | converge completion | `forming` minus ids and the result | `showCopied([result.shot], after: copied)` if `stitchGeneration` is unchanged: a stitch with pins shows Copied once its first rendering is done, and none if it failed |
| converging | `slideOut` | `flights.end` makes each piece answer `dropped` | completion runs a turn later (`TransitionLayer.swift`); the result then comes up as a lone thumbnail through `showCopied` → `show` → `present`, which cancels the slide-out's `slidOut` |

**Invariants**

- The image is never on screen twice, and a stitch never finishes in silence. Checked by: nothing on the controller side.
- Neither Cmd+A nor `targetCards()` filters forming cards, so a key can act on the result slot.
- The destination frame is computed once; a card inserted during the converge moves the slot.

**Late and concurrent answers**

- `reshape` skips forming cards.

### shiftUp and card entrance (implicit)

Owner: `ThumbnailController.shiftUp`. Tests: none.

Inserts a card into the open stack without animating the layout change; the new card slides in after the old ones are lifted back.

**States**: `model.entering` (`StackModel.swift`), `model.lift`, `model.liftLeft` (`StackModel.swift`), `model.offscreen`, `model.scroll`.

**Transitions**

| State | Event | Next state | Effects |
|---|---|---|---|
| visible stack | `shiftUp` | card inserted at 0, parked in `offscreen`, `entering` = it; `addLifts`: every old card gets a part of its `lift` for the move, and that part of `liftLeft` is 1; `scroll = 0` | synchronous |
| next turn, or once `SentPinsHold` is clear | `first`, while visible | card removed from `offscreen`, unless `steppedAside` | then `withAnimation`: `liftLeft = 0`, `removeOverflow()`, and `relayout()` if it dropped a card; `lift` keeps its values, drawn times 0 |
| `shiftUpDuration` later | clear | `entering` cleared if still this card | — |

**Invariants**

- `StackModel.removeOverflow(over:)` drops the oldest card that is not in `outCards`, `forming` or `shown` (a card an agent pointed the person at with `vignette://show`, until it leaves the column, opens or is shown again), and none while a chunk of older cards is being read or once one added a card (`OlderShots.columnLimit`).
- A dismissal before `first` stays: `first` runs only while visible.

**Late and concurrent answers**

- The `entering` clear compares ids. A second insert takes a part of its own, and the first's runs out under it. `present` lifts kept cards the same way.

### UndoTimeline (explicit)

Owner: `UndoTimeline.swift`, `UndoTimeline+Moves.swift`, `UndoTimeline+Tracking.swift`, `UndoTimeline+Connections.swift`; `ThumbnailController.putBack` and `bringBack` place the cards, `ThumbnailController+Timeline.swift` feeds it the run's effects and opens or closes the annotator for it. Tests: `UndoTimelineTests` (`+Moves` for what waits, `+Renames` for names), `AnnotationRunTests.testUndoingTheOpeningEndsTheRunWithNoHandSoTheKeysStayWithTheStack`, `FolderWritesPutBackTests.testAFilePutBackFromTheTrashIsNoCaptureAndHoldsBackOlderRemovals`.

Cmd+Z and Shift+Cmd+Z while the stack or the editor has the keys (`docs/rules/undo-timeline.md`). **States**: `undoSteps` and `redoSteps`, each step a `Name`, an `Action` (`putBack`, `trashAgain`, `unstitch`, `restitch`, `draw`, or `late`, which holds the place of a late run's opposite step), `editor` (the screenshot in the editor while the step is next, with its history's depth and its file's identity) and `then` (the same once it has run); `leaving`, the screenshot the run took out of the editor until it opens another or ends; `asked`, an opening or a close an Undo or Redo is waiting for; `seen`, the editor's step counts when last read; `inEditor`, the screenshot it saw open; `inFolder`, the files (`TrackedFile`) by their names now; `inTrash`, those in the Trash; `returning`, those coming back; `late`, a run set aside while its files still move; `run`, the Undo or Redo under way, whose files may still be moving; `waiting`, the keys and steps behind it or behind a Delete still moving.

| State | Event | Next state | Effects |
|---|---|---|---|
| any | `trash` (Delete) | `putBack` on the undo list, its `Removal` moving, redo list cleared into `redoBefore` | cards leave, files on their way to the Trash |
| a `Removal` moving | its files moved, some went | the step keeps the ones that went | cards of the others come back |
| a `Removal` moving | none went | step gone; `redoBefore` back on the redo list, below what was undone since, or handed to a moving Delete just above; gone if another step is above | its cards come back |
| `putBack` on top, its `Removal` moving | Cmd+Z | the key in `waiting`, bound to it | — |
| `run` set (an Undo or Redo whose files move) or `waiting` not empty | Cmd+Z, Shift+Cmd+Z, or a new step | in `waiting` | — |
| `waiting` not empty, `run` nil, not `asked` or `leaving` | files moved, a run ended, `editorOpened` or `editorEnded` | the first waiting key runs or step joins the undo list | a bound key whose Delete failed does nothing; an unbound one beeps when the editor shows another screenshot, or has made a step, since it was pressed or the key before it ran |
| `run` set or `waiting` not empty, the editor has made a step since (`stepsEditorNow`) | Cmd+Z | unchanged | the editor's own step is undone at once |
| a key in `waiting` | `patience` (2 s) passed | every key in `waiting` gone | one beep; `[undo] gave up …` |
| `run` set, its files moving | `patience` passed | the run in `late`, `run` nil, a `late` step on the other list | what waited goes on; `[undo] … is late` |
| `late` set | Cmd+Z or Shift+Cmd+Z whose step moves files, is the `late` one, or opens or closes a screenshot the run is moving | unchanged | beep |
| `late` set | its files moved | `late` nil; its opposite step where the `late` step is, or that step gone when it had nothing to take back. A step made since has cleared it from the redo list | as the run would have ended |
| any | `stitched` | `unstitch` on the undo list, redo list cleared | — |
| `asked` nil | `editorOpened` (`prepare`), `leaving` nil | Open Drawing on the undo list, from nothing; redo cleared | — |
| `asked` nil | `editorLeft` (`park`, `abandon`) then `editorOpened` | Open Drawing from the screenshot that left | — |
| `asked` nil | `editorLeft` then `editorEnded` (`endRun`), its file still there | Close Drawing on the undo list | — |
| `asked` set | `editorOpened` of what it asked, or `editorEnded` | `asked` nil, nothing recorded | — |
| a screenshot open, its depth above the next step's | Cmd+Z | — | the editor's own Undo |
| a screenshot open, its depth below the next redo step's | Shift+Cmd+Z, the editor can redo | — | the editor's own Redo |
| `putBack` on top | Cmd+Z, a file came back | `trashAgain` on the redo list | files back, `putBack` cards, the screenshot that was in the editor opens again, VoiceOver hears "Undo Move to Trash" |
| `unstitch` on top | Cmd+Z, the stitch trashed | `restitch` on the redo list | pieces' cards back first, then the stitch to the Trash |
| `draw` on top | Cmd+Z, `then` names a screenshot | `asked` = its opening, the opposite `draw` on the redo list | `annotate`: its flights |
| `draw` on top | Cmd+Z, `then` nil, the corner the stack | `asked` = close | `.undo` |
| `draw` on top, `then` nil, a screenshot open | Cmd+Z over lone thumbnails | — | beep |
| `draw` on top whose `then` the editor shows | its key | step gone | the step below runs |
| redo steps on top | Shift+Cmd+Z | the opposite on the undo list | the step again |
| redo steps | the editor's step counts changed since `seen` | redo list cleared | — |
| any step on top | its files moved since | step gone, nothing on the other list | beep, `[undo] can't …` |
| `asked` or `leaving` set | its key | — | beep |
| a step of the timeline next | a held key's repeat | — | nothing |
| its list empty, and no editor step to run | its key | — | beep |
| any | opens with fewer steps than `leftAt`, or its message was sent (`messageStepsLeft`) | its depths move down by as many | — |
| any | a rename in the folder | the file by the old name takes the new one | — |
| any | a file went to the Trash, or is back | `inTrash`, or `inFolder` | — |

**Invariants**

- A step that runs leaves its opposite on the other list, and one that cannot leaves nothing. Checked by: `UndoTimelineTests`.
- Cmd+Z walks back through Delete, the opening, the editor's steps, the close and Stitch in the order they were made, and Shift+Cmd+Z forward the same way. Checked by: `UndoTimelineTests.testUndoWalksBackThroughDeleteOpenMarksCloseAndStitchInTheOrderTheyWereMade`.
- A step acts on its own file, never on another that took its name by a rename. Checked by: `UndoTimelineTests+Renames.swift`.
- An opening stops Cmd+Z at its own start. Checked by: `UndoTimelineTests.testASecondOpeningOfAnImageStopsAtItsOwnStartAndItsEarlierStepsWaitAtTheirPlace`.
- A card comes back before the older card still in the column that followed it. Checked by: `UndoTimelineTests.testACardGoesBackBeforeTheOlderCardThatIsStillThereElseAfterTheNewerOne`.

**Late and concurrent answers**

- A put-back file's watcher report comes later; `FolderWrites.pendingPutBacks` makes `arrived` swallow it, and `writtenAt` holds back a removal from an older listing.
- `putBack` does nothing while the stack is closed: the next stack lists the file.

### StackSweep (implicit)

Owner: `StackSweep.swift`. Tests: `StackModelTests.testASweepWhoseFirstCardLeavesStartsAgainFromTheCardUnderThePointer`.

The drag-select gesture over the selection circles, with auto-scroll while the pointer is near an edge.

**States**: `anchor: UUID?` (a card's id), `selecting`, `before`, `fromTop`, `autoScrollLink`.

**Transitions**

| State | Event | Next state | Effects |
|---|---|---|---|
| any | `move(toYFromTop:)` from `model.onSweep` | `anchor` set; selection updated; maybe starts the link | sends `selected` |
| any | `end()` from `onSweepEnd`, `insert`, `present`, `remove`, `stitched`, `putBack` | `anchor`, `fromTop`, link cleared | — |
| link running | display-link tick | — | stops itself when `!isVisible()`, `!model.isStack` or speed is 0; `dt` clamped for a stalled run loop |

**Invariants**

- `anchor` names the card the drag started on, by id; when that card has left, the next move starts a new sweep. Checked by: `StackModelTests.testASweepWhoseFirstCardLeavesStartsAgainFromTheCardUnderThePointer`. `removeOverflow` and `slideOut`'s final `removeCards` do not call `end()`; the id anchor makes that safe.

### HotKey (implicit)

Owner: `HotKey.swift`. Tests: none (`HotKeySpecTests` parse key strings only).

One Carbon global hotkey with a hold timer.

**States**: `isDown`, `holdTimer`, `ref`, a static `keys` table.

**Transitions**

| State | Event | Next state | Effects |
|---|---|---|---|
| `isDown` | Carbon pressed | — | — (ignored) |
| not `isDown` | pressed | `isDown = true` | `action()`; arm the hold timer |
| any | released | `isDown = false`; timer invalidated | — |
| armed | hold timer fires | — | `hold()` |

**Invariants**

- Only a release event clears `isDown`, so a lost release leaves the shortcut dead until the setting changes. Checked by: nothing.

### ModifierTap and KeyMonitors (implicit)

Owner: `ModifierTap.swift`, `KeyMonitors.swift`, `KeyQuiet.swift`. Tests: `KeyQuietTests.swift`.

The double tap. `KeyMonitors` installs global and local monitors once Accessibility is granted, or at once where it is optional, the global ones through `GlobalEvents`.

**States**: `ModifierTap.count`, `last`, `holdTimer`, `monitors`, `quiet` (nil where the letters are heard); `KeyMonitors.monitors`, `retry` (a 2 s timer).

**Transitions**

| State | Event | Next state | Effects |
|---|---|---|---|
| any | `flagsChanged` of another modifier | `count = 0` | hold timer kept |
| any | this key released | hold timer invalidated | — |
| any | this key down with `mods == flag` | `count + 1`, or 1 when the last tap was `window` (0.4 s) or more ago | once `count >= taps`: `count = 0`, `action()`, arm the hold timer |
| any, with `quiet` | this key down too soon after a key press (`KeyQuiet`) | 0 | — |
| any | any `keyDown` or click, global or local | `count = 0`; timer off | — |
| not trusted | retry timer | — | once trusted: `remakeAll()` |
| installed, the permission optional | the grant changes, read every 2 s (`watchGrant`) | installed | `remakeAll()` |
| any | `KeyMonitors.remakeAll()` | trusted, or the permission optional: installed; else waiting on the retry timer | its monitors go first; `GlobalEvents` makes its own again |

**Invariants**

- A hold fires only while the one key is held alone. Checked by: nothing; another modifier does not stop the timer.

**Late and concurrent answers**

- A global and a local monitor both report one event; only an event newer than the last passes, `KeyMonitors.swift`. Callbacks hold `self` weakly.

### StackSwipe (explicit)

Owner: `StackSwipe.swift`, run by `StackSwipeDriver` and fed by `ThumbnailController.scroll`. Tests: `StackSwipeTests`.

A sideways two-finger swipe moves the column toward the edge and closes the corner. **States**: `phase` is `idle`, `touching`, `deciding`, `vertical`, `horizontal(raw)`, `closing` or `leaving`, with `offset`, a spring and `carriesColumn` (`model.swipeExit`).

| State | Event | Next state | Effects |
|---|---|---|---|
| not `closing`, `leaving` | `mayBegin` | `touching`; a spring stops | — |
| not `closing`, `leaving` | `began` | `deciding`; a spring stops | — |
| `deciding` | `changed` under 3 pt | unchanged | — |
| `deciding` | `changed` | `horizontal` if sideways and swipes are on, else `vertical` | `moved` or `scrollColumn` |
| `horizontal` | `ended` toward the edge fast enough, or past the distance and not moving back that fast | `closing` | `close`: `dismiss(by: .swipe)` |
| `horizontal` | other `ended`, `cancelled` | `idle`, springing to 0 | — |
| `horizontal` | swipes turn off | `vertical`, springing to 0 | — |
| `closing` | `leave` from `slideOut` | `leaving`, springing past the edge | `carriesColumn` |
| `closing` | the dismissal did not happen | `idle`, springing to 0 | `cancelClose` |
| `closing`, `leaving` | `presented` from `present` | `idle`, springing to 0 | `carriesColumn` until it lands |
| any | `reset` from the removal | `idle`, offset 0; the last axis stays | — |
| `vertical` | `ended`, `cancelled` | `idle` | `scrollColumn` |
| `idle`, `touching`, `vertical` | `changed` | unchanged | `scrollColumn` |
| `idle`, `touching`, `deciding` | `ended`, `cancelled` | `idle`, springing to 0 if off it | — |
| not `closing`, `leaving` | momentum | unchanged | `scrollColumn` after a vertical gesture |
| not `closing`, `leaving` | no phase (a wheel) | unchanged | `scrollColumn` |
| `closing`, `leaving` | any scroll | unchanged | — |

**Invariants**

- Momentum after a sideways gesture moves nothing, and a gesture without `began` never swipes. A leaving column is never caught. Checked by: `StackSwipeTests`.

### StackAreaReader (implicit)

Owner: `StackAreaReader.swift`. Tests: none.

Reads where the Dock's tiles are, so the column steps around them. The read can fail while the Dock is starting.

**States**: `dockTiles` (the last good read), `askedOn` (the screen the main thread last waited on), `isAsking` (a read off the main thread is out), `dockRetry`, `dockReadsLeft`.

**Transitions**

| State | Event | Next state | Effects |
|---|---|---|---|
| not visible, or `askedOn` is another screen | `read` (every `layoutPanel`) | `askedOn` = this screen | the Dock is read on the main thread |
| visible, `askedOn` is this screen | `read` | `isAsking` | the last answer is used and the Dock is asked off the main thread |
| `isAsking` | the answer, tiles moved | `dockTiles` updated | cancel the pending retry; `relayout` when visible |
| any | a read fails | `dockTiles` kept | schedule one retry in 0.5 s, at most 8 per presentation |
| any | a read succeeds | `dockTiles` updated | cancel the pending retry |
| any | `presented` (when `visible` becomes true) | `dockReadsLeft` reset, `askedOn` nil | — |
| retry fires | not visible | — | dropped |
| retry fires | visible | `isAsking` | the Dock is asked off the main thread |

**Invariants**

- At most one retry is pending (`dockRetry == nil` before scheduling), and at most one read is out (`isAsking`). Checked by: nothing.

**Late and concurrent answers**

- An answer asked for before the main thread last waited for the Dock (`waits`) is dropped.
