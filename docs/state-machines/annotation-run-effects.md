# The annotation run: effects, window and focus

This file continues [The annotation run: the transitions and the run](annotation-run.md), which has the area's introduction and terms.

### ThumbnailController, the run's effect layer (implicit)

Owner: `ThumbnailController.swift` (`handle`, `perform`). Tests: none.

Carries out the run's effects and keeps the stack, the dim and the keys in step with it.

**States**: the properties that together say "an annotation is on screen".

- `run`. `sessionCard`, the card the run has open: set in `perform(.prepare)`, nil at `.endRun`. `annotating` is `run.isActive ? sessionCard : nil`.
- `annotationFrame`, `parkedMarks`, `captureOrigin`, `flightPress`.
- `model.annotating` and `flights.staysUp`: flipped together at the end of `handle` when `model.annotating != run.isActive`, which sends `keys.send(.editorOpened)` or `.editorClosed(ending, lands:)` with the `ending` from this batch's `endRun`, and `lands` false when its picture left the screen.
- `model.outCards` holds the session card's id from `.prepare` until `returnCard` arrives or `.hideAnnotator`, except while a lone thumbnail is out of the panel; a card that leaves with a dismissed column keeps it until the slide-out's completion empties `outCards`.
- `dim`: shown at `.prepare`, hidden only at `.endRun`.

**Transitions** (effect, guard, result)

| State | Event | Next state | Effects |
|---|---|---|---|
| any | `.prepare` | `sessionCard` set, card in `outCards` and out of `offscreen`, dim shown, `parkedMarks` cleared | returns silently when the stack has no card for the key (not reachable, `opens` made the card first) |
| any | `.show` | — | `onAnnotatorShow`; a lone card with others in the corner moves its slot above them (`moveToTop`); alone there it leaves the panel until another comes up (`comeUp`) or the stack does (`presentStack`), unless `run.returnsCard` is false by then |
| any | `.park` | `parkedMarks = annotatorMarks()` | `onAnnotatorHide` then `send(.parked(opening))` |
| any | `.abandon` | `parkedMarks` set | `onAnnotatorAbandon` |
| any | `.returnCard` | card home, or off the screen for a lone thumbnail with no notice to show (`leavesAtOnce`) | needs `sessionCard.key == opening.key`; re-inserts the card when the panel lacks it (`returnCard`), behind the first lone thumbnail (`moveBehindFront`) |
| any | `.hideAnnotator` | `parkedMarks = nil` | with `leavingWithColumn` naming the card and the stack not visible, flies the image to its slot's place off the screen; otherwise ends the flight; clears `leavingWithColumn` |
| any | `.endRun` | `sessionCard = nil` | `dim.hide()` |
| any | `.landed`, `.liftFlight` | — | each needs `sessionCard` |
| any | `.handOverPresses` | — | `flightPress.ready(key)` |
| any | `.join`, `.next`, `.queued` | — | `.join` is a no-op; the others only log |

**Invariants**

- The editor is open exactly while the run is (a code comment says so). Checked by: nothing; the reducer tests cover only `endRun` once per run.
- `parkedMarks` is consumed by `homeFlightMarks` and cleared at `.prepare` and `.hideAnnotator`. A stale value is used only when its `drawing.key` matches the card. Checked by: nothing.

**Late and concurrent answers**

- `slideOut` turns every card still flying home offscreen, records the annotator's card and its slot's place off the screen in `leavingWithColumn`, and sends `.dismiss`. The flight starts at `.hideAnnotator`, in the same turn at zoom 1 and after the fit-out when zoomed. A stack presented again before then makes `visible` true, and `.hideAnnotator` ends the flight instead.
- `handle` runs `makeRoom` once for a batch, so a swap is one column.
- `flightPress.ended` for an image no longer in the editor.
- `perform(.park)` sends by opening id, so the reducer drops a late `parked`.
- A rename updates `sessionCard` before `send(.renamed)`, so `returnCard`'s key compare holds.
- `annotate(_:from:)` calls `startAnnotating` after the capture's decode with no check that anything changed, and `captureOrigin` survives an ignored annotate until the next `prepare` of that key or the next `startAnnotating`.

### AnnotationController session (implicit)

Owner: `AnnotationController.swift` and its extensions `+Opening`, `+ShowingAndHiding` and `+Title`. Tests: `AnnotationControllerPressTests`, for presses over the image only.

The annotator window and editor for the image the run opened. It is reused; the run's effects drive it.

**States**: the properties together.

- `current: Screenshot?`: set in `prepare`, nil in `hide` and `abandon`. `opened: Opening?`. `opening` is `current == nil ? nil : opened`.
- `windowUp` (true after `show`, false at `prepare`), `editorUntouched`.
- `eventProbe: Timer?`, `outsideClick`, `removal` (`WindowRemoval`), `titleReveal`, `inkMeasurement`. The zoom properties belong to the flights area.

Phases, derived:

1. Closed: `current == nil`, window hidden or absent.
2. Prepared: `current != nil`, `windowUp == false`, alpha 0, keys held.
3. Shown: `windowUp == true`, `outsideClick` running unless the corner is the stack, `eventProbe` running until it answers.
4. Hiding: `current == nil` while `fitBeforeHide` is pending (zoomed, or with a re-fit in flight).
5. Removing: `removal` pending (`hideWindows`); the window is still ordered in.

**Transitions**

| State | Event | Next state | Effects |
|---|---|---|---|
| any | `prepare` | Prepared | cancels `removal`; resets `windowUp`, `editorUntouched`, zoom and title reveal (`.opened` / `.closed`) |
| Prepared | `prepare` with an unreadable image | Prepared | calls `cancel()`, so `onClosed(.back)` reaches the run as `.cancel`, held until the batch ends |
| Prepared | `show` | Shown | needs `current != nil` |
| Closed | `show` | — (ignored) | — |
| `current != nil` | `cancel(how)` | — | `onClosed(how)` only; hides nothing |
| `current == nil` | `cancel` | — (ignored) | — |
| any | `hide(then:)` | Hiding (zoomed or re-fitting) or Removing | `current = nil`, `park()`, `fitBeforeHide`, then `hideWindows` and `then()` |
| `current != nil` | `abandon` | Removing | `zoom.reduce(.close)`, `current = nil`, `park()`, `hideWindows()` |
| `current != nil` and `opened == opening` | `renamed` | — | re-keys `current` |
| Hiding | `renamed` | — (ignored; `opened` keeps the old key, so the flight home loses the title, `takeTitle(of:)`) | — |
| Removing | `removal` ends | Closed | window ordered out, `editor.clear()`, `onWindowGone`, which clears `ThumbnailController.annotatorIsUp` |
| any | `landed` | — | `run(.landed)` on the zoom, `editor.openFirstPin()`, sets the shadow, `revealTitle(.landed)`; not guarded by opening or `current` |

**Invariants**

- Each `prepare` is ended by one `hide` or one `abandon`. Checked by: nothing in the controller; the run emits one `park` or `abandon` per opening.
- The window and editor are reused, and the last image's `removal` must not take them (a code comment says so). Checked by: `removal.cancel()`.
- `eventProbe` never answers for an opening that ended. Checked by: the compare and `stopProbe()` in `hide` and `abandon`.
- `onClosed`, `onFinished` and `onSend` rely on `current != nil` meaning "the run's current opening". That holds because `hide` clears `current` in the call that begins the park, and the run emits `prepare` only after `parked`. Checked by: nothing.

**Late and concurrent answers**

- The `loaded` decode: dropped unless `self.opening == opening`.
- The `eventProbe` answer: compares `opening`; after 0.5 s it reports that the window takes events anyway.
- The `revealTitle` 0.5 s wait: compares `opened == opening` and `current != nil`.
- The ink `Task`: compares `inkMeasurement` and `current != nil`. `measureTitleInk` returns early without bumping it when the next image has no title, so a stale answer lands on a `.closed` reveal with no visible effect.
- `offerTyping`: needs `windowUp`, `editorUntouched` and `current != nil`.
- `fitBeforeHide`: answers once (`answered`) from the tween or a deadline 0.3 s past the longest spring.
- Esc during the zoomed fit-out: dropped by `cancel`'s `current != nil` guard.
- `dropped:` closure of a flight: calls `onAnnotatorLanded` with no opening compare (`ThumbnailController.swift`); `TitleReveal` ignores a late `landed` once closed.

### TitleReveal (explicit)

Owner: `AgentTitle.swift`. Tests: `AgentTests.testATitleShowsOnceItHasLandedAndKnowsItsInkOrOnceTheWaitForItEnds`. Driven by `AnnotationController.revealTitle`.

Decides when an image's title fades in: after the flight lands and its ink is known.

**States**: `flying(inkKnown)`, `waiting(since)`, `shown`, `closed`. Inputs: `opened`, `inkKnown`, `landed`, `waitEnded`, `closed`.

**Transitions**

| State | Event | Next state | Effects |
|---|---|---|---|
| any | `opened` | `flying(false)` | — |
| any | `closed` | `closed` | — |
| `flying` | `inkKnown` | `flying(true)` | — |
| `waiting` | `inkKnown` | `shown` | `.show(waited)` |
| `flying(true)` | `landed` | `shown` | `.show(0)` |
| `flying(false)` | `landed` | `waiting` | `.waitForInk` |
| `waiting` | `waitEnded` | `shown` | `.showInAppearanceInk` |
| anything else | any | — (the `default` row) | — |

**Invariants**

- A late `landed`, `inkKnown` or `waitEnded` after `closed` is ignored. Checked by: the `default` row and that test.

**Late and concurrent answers**

- The wait timer compares the opening id: `AnnotationController+Title.swift` (`revealTitle`).
- The sent line reads its words 0.05 s after `shown` and compares the opening id then, at each look at its age and as its words leave the field (`AnnotationController+Sent.swift`).

### WindowRemoval (implicit)

Owner: `WindowRemoval.swift`. Tests: none.

Takes the annotator window down after the flight home covers the frame. The live ink note's popover holds one of its own. State: `generation`, `link`, `left`, `remove`.

**States**: idle, started (waiting for the turn after this one's commit, `AfterCommit`), counting (display link running, `left` refreshes to go).

**Transitions**

| State | Event | Next state | Effects |
|---|---|---|---|
| any | `start` | started | cancels first; the turn after the commit runs `hide`, installs a display link, runs `remove` after 3 refreshes |
| started or counting | `cancel` | idle | bumps `generation`, kills the link, drops `remove` |

**Invariants**

- A removal cancelled before that turn runs neither `hide` nor `remove`. Checked by: the `generation` compare.

**Late and concurrent answers**

- A display link that never fires (display asleep): `remove` never runs and the editor's image stays held until the next `prepare`. No guard.

### OutsideClick (implicit)

Owner: `OutsideClick.swift`. Tests: `OutsideClickTests`, for which presses lead to another app.

Reports a click outside every window of the app. State: `monitor: Any?`. The annotator starts it in `show` (`AnnotationController+ShowingAndHiding.swift`) unless the corner is the stack, whose own watch then decides a click outside (`show(watchesClickOutside:)`, passed `!keys.isStack` by the run's `.show` effect), and stops it in `hide` and `abandon`; `start` replaces an earlier monitor. The handler ignores clicks before `watching` (`settling`, which defaults to 0 in `OutsideClick.start`; the annotator passes 0.15 s as `outsideClickSettling`) and checks the window under the cursor first. Each press goes to `TypingKeeper.pressedOutside` first, and one that leads to another app (`leadsAway`) to `FocusReturn.windowPressed`, both before the handler. `OutsideClick.leave` runs the handler of the watch that is on without a click, when a comment is chosen in the menu bar icon's menu (`LiveInk.openComingComment`).

### FocusReturn (implicit)

Owner: `FocusReturn.swift`. Tests: none.

Remembers where the focus goes back to. State: `previousApp`, `previousAppSince`, `handedBackAt`, `pressedAt`, `releaseSeenAt` and a weak `ownWindow`. `sessionStarting` records a titled key window (only if Vignette is active); another app's activation (a regular app other than System Settings) clears `ownWindow` and sets `previousApp`, unless the annotator is open and the app came forward with no sign of the person's (`TypingKeeper.cameForward`); `annotatorCloses` records an app that did (`cameByItself`) and is still in front, unless Vignette is active or was taking the keys back; `restore` prefers a visible `ownWindow` and does not clear it, so it persists until another app activates. `windowPressed` sets `pressedAt`, and any other app's activation or `sessionStarting` clears it; while it is set, `restore` asks every `looksEvery` whether the button is up, waits until `comesWithin` after it first saw it up (`releaseSeenAt`), and does nothing if it was cleared meanwhile. `CornerKeys` calls `restore` on `.restoreFocus`; live ink and Vignette's own titled windows, as they close, call it too.

### TypingKeeper (implicit)

Owner: `TypingKeeper.swift`, with the decision in `TypingHold.swift` and the held letters in `TypingKeyTap.swift`. Tests: `TypingHoldTests`, `TypingKeyTapTests`.

Keeps the keys in the field being typed in. It watches from `AnnotationController.prepare` until `hide` or `abandon`. While it watches:

| State | Event | Next |
|---|---|---|
| typing | an app comes forward, `TypingHold` keeps | taking back |
| typing | an app comes forward, `TypingHold` lets | typing until the window resigns the keys, which ends typing at once (`letGo`) |
| typing | the window resigns the keys, Vignette is no longer active and the field may keep them | awaiting the app (`awaitsApp`, 60 ms) |
| typing | the window resigns the keys otherwise | typing ended |
| awaiting the app | the app comes forward | taking back, or typing ended |
| awaiting the app | 60 ms pass | typing ended, and it counts as the person's sign |
| taking back (`keeping`) | the window is key and Vignette is in front | typing; the held letters go to the field |
| taking back | 0.4 s pass | typing ended; the held letters go to the app in front |
| taking back, or typing again | `OutsideClick` hears a press on that app's window, made before the app was refused (`lastRefused`) | typing ended; the held letters are given back and that app is activated |
| any | `stop` | not watching |

`turn` counts the waits, so a check that a later event overtook does nothing.
