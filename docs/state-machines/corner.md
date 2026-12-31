# The corner and the stack: the corner

The corner is the screen edge where Vignette shows screenshot cards: a few lone thumbnails, or the stack, a column of recent cards that takes the keyboard. `CornerPresentation` decides which one is showing and who holds the keys. `CornerKeys` and `ThumbnailController` run what it decides.

### CornerPresentation (explicit)

Owner: `CornerPresentation.swift`, held by `CornerKeys.presentation` (`CornerKeys.swift`). Tests: `CornerPresentationTests.testLoneThumbnailsNeverTakeTheKeys`, `testTheShortcutTakesTheKeysBeforeItListsThenOpensTheRecentStack`, `testTheShortcutWithNothingToShowLetsTheKeysGo`, `testTheShortcutClosesTheRecentStack`, `testSelectingInTheCornerMakesItAKeyedStackOfItsOwnCards`, `testEscFromTheCornersEditorMakesTheCornerAKeyedStackOfItsOwnCards`, `testTheFocusGoesBackOnceTheColumnHasSlidOut`, `testRandomSequencesKeepTheKeysWithTheStack`, and the others in that file.

A pure reducer. It decides whether the corner shows lone thumbnails or the stack, when the panel takes and gives up the keys, and when focus goes back to the app the person was in. The controller sends it events through `CornerKeys.send`; it returns effects.

**States**: `mode` (`CornerPresentation.swift`) is `.hidden`, `.thumbnails` or `.stack(recent: Bool)`. `recent` is true for the stack the shortcut lists and false for a stack made from the corner's own cards. Flags: `editorOpen`, `listing` (a recent listing is in flight), `stackOnLanding` (private: the card now in the editor becomes a stack when it lands). Derived: `isStack`, `becomesStack` (`stackOnLanding && mode == .thumbnails`), `isKeyed` (`isStack && !editorOpen`), `leavesOnItsOwn` (`mode == .thumbnails && !listing`).

Events and who sends them:

- `cardsShown`: `ThumbnailController.present`.
- `shortcut(StackRequest)`: `toggleRecent`, from `AppDelegate.pressRecent` (hotkey fire and hold, menu, `vignette://recent`).
- `listed(found:)`: `openRecent`, always in the same drain as the `listRecent` effect.
- `selected`: `StackSweep.move`, through a closure.
- `editorOpened`, `editorClosed(RunEnding?, lands:)`: `handle`, when `model.annotating != run.isActive`.
- `cardLanded(id, others:)`: `returnCard`'s `arrived`, only if `visible`.
- `dismiss(reason)`: `ThumbnailController.dismiss(by:)` (guarded by `visible`), Esc in `handleKey`, the `OutsideClick` callback (`CornerKeys.swift`, not guarded by `visible`).
- `slidOut`: end of `slideOut`'s `asyncAfter`, only when its generation still matches.

Effects: `holdKeys`, `takeKeys(.current | .card(id))`, `releaseKeys`, `restoreFocus(reason:)`, `closeEditor`, `listRecent`, `slideOut(reason)`.

**Transitions**

| State | Event | Next state | Effects |
|---|---|---|---|
| `listing` | `cardsShown` | unchanged; `stackOnLanding = false` | — (ignored) |
| not `listing` | `cardsShown` | `.thumbnails`; `stackOnLanding = false` | `releaseKeys` (also downgrades a `.stack`) |
| not a stack | `shortcut` | unchanged; `listing = true`; `stackOnLanding = false` | `holdKeys`, `closeEditor` if `editorOpen`, `listRecent` |
| `.stack(recent: true)`, or `.stack(false)` with `editorOpen` | `shortcut` | `.hidden` | `releaseKeys`, `slideOut` |
| `.stack(false)`, no editor | `shortcut` | unchanged; `listing = true` | `holdKeys`, `listRecent` |
| any | `listed(found)` | `listing = false`; `.stack(true)` if `found` | `releaseKeys` alone if not a stack and not `found`; otherwise `takeKeys(.current)` unless `editorOpen` |
| `.thumbnails`, no editor | `selected` | `.stack(false)` | `takeKeys(.current)` |
| other | `selected` | — | — (ignored) |
| any | `editorOpened` | `editorOpen = true`; `stackOnLanding = false` | `releaseKeys` |
| any | `editorClosed(e, lands)` | `editorOpen = false`; `stackOnLanding = (lands && e == .back && mode == .thumbnails)` | `restoreFocus` when `e` is non-nil and not `.shortcut`; else — |
| `.thumbnails`, `stackOnLanding`, no editor, `others` | `cardLanded` | `.stack(false)` | `takeKeys(.card(id))` |
| `isKeyed` | `cardLanded` | — | `takeKeys(.card(id))` |
| other | `cardLanded` | `stackOnLanding = false` | — |
| not `.hidden` | `dismiss` | `.hidden`; `stackOnLanding = false` | `releaseKeys`, `slideOut(reason)` |
| `.hidden` | `dismiss` | — | — (ignored) |
| `.hidden` | `slidOut` | — | `restoreFocus` |
| other | `slidOut` | — | — (ignored) |

**Invariants**

- The backdrop and the click-outside watch exist exactly while `isStack`. Checked by: construction in `CornerKeys.send`. No test asserts it.
- The panel accepts keys only as the keyed stack, or while `listing`, or while the shortcut closes the editor. Checked by: `testRandomSequencesKeepTheKeysWithTheStack`.
- `takeKeys` is emitted only once the editor is closed. Checked by: the same test.
- `cardsShown`, `editorClosed(nil)`, `slidOut` and `dismiss` never give the corner the keys. Checked by: the same test.
- Focus is restored only after a hand closed the editor or the column slid out. Checked by: the same test.
- `cardsShown` leaves `becomesStack` false. Checked by: the same test.
- `mode == .stack` implies the controller's `visible` is true. Checked by: nothing. The random test never sends `cardsShown` or `selected` while a stack is up, so the "`cardsShown` downgrades a stack" row is unexercised.
- `mode == .thumbnails` can hold while `visible` is false and the panel is ordered out, after `takeOutOfPanel` (`ThumbnailController.swift`). This is intended; nothing checks it.

**Late and concurrent answers**

- Events sent inside effects (`present` sends `cardsShown`, `openRecent` sends `listed`, the run sends `editorClosed`): `EventHold` queues them and runs them in order after the current event.
- `cardsShown` inside the shortcut's own `listRecent`: ignored by `guard !listing`, `CornerPresentation.swift`.
- A second shortcut during a listing: cannot interleave. `openRecent` always sends `listed` in the same drain, which resets `listing`.
- `listed` while a zoomed editor is still closing: `takeKeys` is skipped (`CornerPresentation.swift`); the card landing takes the keys later (`cardLanded`, `isKeyed`).
- Shortcut during a slide-out: mode is `.hidden`, so it lists again. `present` reverses the dismissal (`reusing`, `ThumbnailController.swift`); the `dismissGeneration` bump cancels the removal.

### CornerKeys window side (implicit)

Owner: `CornerKeys.swift`. Tests: none.

Runs the reducer's effects on the panel, the backdrop and the click-outside watch (`runWindowSide`).

**States**: `panel.acceptsKeys` (set only in this file), `panel.isKeyWindow`, `heldPanelUp` (the panel was brought up only for a listing), `heldAt`, backdrop shown, `outsideClick` started, and a 0.1 s retry.

**Transitions**

| State | Event | Next state | Effects |
|---|---|---|---|
| any | `holdKeys` | `heldPanelUp = !panel.isVisible`; `heldAt` set | `orderFrontRegardless` if the panel was down; `acceptsKeys = true`; `makeKey` |
| any | `takeKeys` | `heldAt` cleared | `acceptsKeys = true`; `makeKey`; one retry after 0.1 s |
| any | `releaseKeys` | `heldPanelUp`, `heldAt` cleared | `acceptsKeys = false`; resign key; `orderOut` if `heldPanelUp` |
| any | `listed(found: true)` | `heldPanelUp = false`, before the reducer runs | a panel brought up for the listing stays once cards fill it |

**Invariants**

- `heldPanelUp` is true only between `holdKeys` and the next `listed(true)` or `releaseKeys`. Checked by: nothing (a code comment says so).
- `acceptsKeys` is false while `mode == .hidden` and not listing. Checked by: `testRandomSequencesKeepTheKeysWithTheStack`, on the reducer's effects only.

**Late and concurrent answers**

- The 0.1 s retry re-checks `isKeyed`, `isVisible` and `!isKeyWindow` before acting, `CornerKeys.swift`. The retry and the outside-click callback hold `self` weakly.

### Panel visibility and dismissal in ThumbnailController (implicit)

Owner: `ThumbnailController.swift`. Tests: `PeelStackTests.testTheStackClosesOnceItsLastSheetsHaveLifted`, `testClosingTheStackPartwayLeavesNoSheet`, `testAStackReopenedAsItsGapsCloseStandsWhereItBelongs`.

Decides when the panel is on screen, when cards slide out, and when a slide-out is cancelled. Driven by `show`, the shortcut, dismissals and the annotation run.

**States**: `visible`, `panel.isVisible`, `keys.presentation.mode`, `model.isStack` (`StackModel.swift`; follows `mode` only when mode is not `.hidden`), `model.slidingOut`, `model.offscreen`, `model.cards`, `dismissGeneration`, `shrinkGeneration`, `pinnedDisplay`.

**Transitions**

| State | Event | Next state | Effects |
|---|---|---|---|
| not `visible` | `show` | `visible = true` through `present` | bumps `dismissGeneration`; sends `cardsShown`; then `leaveCorner` |
| `visible` | `show` | card inserted through `insert` | `shiftUp` when the column is non-empty and the entrance is `.slide`; else plain insert; then `leaveCorner` |
| not `visible` | `dismiss(by:)` | — | — (guard) |
| `visible` | `dismiss(by:)` | `slideOut`: `visible = false`; bumps `dismissGeneration`; ends forming flights; flies every card still flying home to its slot's place off the screen; records the annotator's card in `leavingWithColumn`; `model.slidingOut = true`; `offscreen = all cards` | after the slide: if the generation is unchanged and still `!visible`: `orderOut`, remove all cards, clear selection, `outCards`, forming and scroll, `pinnedDisplay = nil`, `squeeze.isListening = false`, send `slidOut` |
| sliding out | `present` | the slide-out is reversed: the same cards turn around, and any other set replaces the column | `dismissGeneration` bumped, so the removal skips |
| lone card in the editor | `takeOutOfPanel` | card removed; if the column is now empty, `visible = false` | `panel.orderOut`; mode stays `.thumbnails` |

Level of the panel (`setPanelLevel`), unchanged while `mode == .hidden`. It runs after every corner event, when `annotatorIsUp` is set and when the last flight goes:

| Corner | Picture | Level |
|---|---|---|
| the stack | any | `.statusBar` |
| lone thumbnails | none out | `.statusBar` |
| lone thumbnails | `annotatorIsUp` | `ThumbnailPanel.underAnnotator` |
| lone thumbnails | only a flight, panel on screen | unchanged |
| lone thumbnails | only a flight, panel not on screen | `ThumbnailPanel.underAnnotator` |

**Invariants**

- A slide-out's removal runs only if `dismissGeneration == gen && !visible`. Checked by: the guard in `slideOut`; `PeelStackTests.testAStackReopenedAsItsGapsCloseStandsWhereItBelongs`.
- After a `slidOut` that finds `mode == .hidden`, focus goes back, unless a live ink field has the keys. Checked by: `CornerPresentationTests.testTheFocusGoesBackOnceTheColumnHasSlidOut`, for the reducer only. The controller path skips `slidOut` when the generation was bumped.

**Late and concurrent answers**

- The shrink after a removal: `shrinkGeneration` check.
- `present` keeps cards the new column still shows (`kept`).
- The `offscreen = []` clear is guarded by `visible`.

### Lone thumbnail timer, `leaveTimer` (implicit)

Owner: `ThumbnailController.swift`, armed by `leaveCorner(after:)`. Tests: none.

Takes lone thumbnails off screen after a delay.

**States**: `leaveTimer` armed or nil, with `keys.leavesOnItsOwn`, `model.hoveredCard`, `run.isActive`, a card in `outCards` that flies, `notices.awaitsAnswer`.

**Transitions**

| State | Event | Next state | Effects |
|---|---|---|---|
| any | `leaveCorner(after:)` from `show`, a `show` call's `place`, `post`, `cancelled`, `awaitingPerson`, `returnCard`'s arrival | newest call sets the time | — |
| armed | `show` of a card that is up and shows a notice, such as the folder's report of a sent comment's card | armed, the notice's time stands | — |
| `!leavesOnItsOwn` | `leaveCorner(after:)` | — | not armed (guard) |
| armed | fires, `hoveredCard != nil` or `run.isActive` or a card flies home or a send awaits an answer or a card's sent pins fold back (`SentPins.isFolding`) | re-armed for 1.5 s | — |
| armed | fires, none of those | — | `dismiss(.timeout)` (no-op when `!visible`) |
| armed | `presentationChanged` with `!new.leavesOnItsOwn`, `perform(.prepare)`, `slideOut`, `present` | nil | invalidated |

**Invariants**

- The newest `leaveCorner` call sets the time, and no timer runs while the stack is up. Checked by: nothing (a code comment says so).
- `leavesOnItsOwn` going false invalidates the timer but going true again does not re-arm it.

### Shown state and the waiting `show` calls (implicit)

Owner: `ThumbnailController+Show.swift`, with the state in `StackModel.shown`, `StackModel.dimsUnshown`
and `StackModel.openedShown`, the waiting calls in `ShowQueue` (`Shown.swift`). Tests: `StackModelTests.testTheOverflowKeepsTheCardsInTheEditorInAStitchAndShownByAnAgent`,
`testACardThatLeavesTakesItsShownNoticeAndTheDimWithIt`, `CardNoticesTests.testAShownNoticeStaysUntilItsShownStateEndsAndTheEndTakesNoNewerNotice`.

`vignette://show` points the person at screenshots already in the folder. Each card a call with
`agent=`, `marks=` or `pins=` names gets a shown state and the `shown` notice, and the corner's other
cards dim. A call with none of these only brings its cards up.

**States**: per card, `shown[card.id]` set or nil. `dimsUnshown`, with `dimTimer`. `openedShown`,
the opening and the session that showed its card. `showQueue`, the calls waiting, with `showWait`,
a 0.1 s timer that looks again. Marks and pins a call brings are written before it is placed (`AppDelegate.show`).

**Transitions**

| State | Event | Next state | Effects |
|---|---|---|---|
| `handInCorner` nil | a call | `shown` set on each named card not in the editor; `dimsUnshown` true | cards come up or join; `shown` notice posted; `leaveCorner(after: 2 × thumbnailSeconds)`; one announcement; `[show] ok` |
| `handInCorner` names a gesture | a call | call added to `showQueue` | `[show] waits for <reason>`; `showWait` armed |
| calls waiting | `showWait` fires with the hand gone | `showQueue` emptied | each call placed in order |
| card's `shown` set | a later call names it | `shown` replaced | `[show] ended … by=replaced`; new notice |
| card's `shown` set | `removeCards` takes the card | `shown` nil; `dimsUnshown` false when none is left | `unshown` posted; `[show] ended … by=left` |
| card's `shown` set | `perform(.prepare)` opens the card | `shown` nil; `dimsUnshown` false when none is left; `openedShown` set when it named a session | `unshown` posted; `[show] ended … by=opened` |
| `dimsUnshown` true | `dimTimer` fires | `dimsUnshown` false | the dim fades out |

**Invariants**

- A `shown` notice never outlives its card's shown state: every end posts `unshown`, and `unshown` takes only a `shown` notice. Checked by: `CardNoticesTests.testAShownNoticeStaysUntilItsShownStateEndsAndTheEndTakesNoNewerNotice`, `StackModelTests.testACardThatLeavesTakesItsShownNoticeAndTheDimWithIt`.
- The overflow never removes a shown card. Checked by: `StackModelTests.testTheOverflowKeepsTheCardsInTheEditorInAStitchAndShownByAnAgent`.
- No call is placed while the hand is in the corner, and calls run in the order they came. Checked by: nothing beyond `ShowQueue.take`, which returns all or none.
