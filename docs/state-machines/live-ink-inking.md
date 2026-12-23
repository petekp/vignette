# Live ink: the hand: the chord and the stroke

Live ink is drawing on the live screen while a two-modifier chord is held. This area is the hand side: the chord, the inking lifecycle, strokes, the event tap that swallows clicks, overlay windows, window tracking, Esc, the focus tour, listening, and the menu hand-off. Asks, notes and responders are in "Live ink: asks and responders".

Almost none of this has an executable contract. `LiveInkTests` covers `HeldChord`, `ListeningEnd`, `SpokenNote`, `InkStroke` and static helpers, and `LiveEscapeTests` covers the pure `LiveEscape.next`. No test constructs `LiveInk`, `LiveInkTap`, `LiveWindows`, `LiveListening` or `LiveInkOverlay`.

### HeldChord (explicit)

Owner: `ModifierChord.swift`. Tests: `LiveInkTests.testBeginsOnExactlyControlAndOptionInEitherOrder`, `testAKeyEndsItUntilTheModifiersAreLetGo`, `testLettingGoOfTheRestOfALargerChordDoesNotBeginIt`, `testAnotherModifierJoiningInterruptsItUntilTheModifiersAreLetGo`, `testDoesNotBeginWithAnotherModifierHeld`, `testIgnoresFlagsThatAreNotModifiers`, `LiveKeyTapTests.testShiftMayJoinTheChordOnlyWhileTheFieldHasTheKeys`, `testTheChordIsPartlyDownFromWhenItBeginsUntilBothItsModifiersAreUp`.

A pure value that turns modifier flags and key presses into `Change`s: `.began`, `.ended`, `.interrupted`. `ModifierChord` feeds it.

**States**: idle (`isHeld` false, `waitingForRelease` false), held (`isHeld`, `ModifierChord.swift`), waiting-for-release (`waitingForRelease`). Waiting means the chord was broken and the pair must be fully released before it can begin again. Beside these, `isAnyDown` is set by `.began` and cleared once the flags are disjoint from the pair, and `shiftMayJoin` is set by `ModifierChord` while the note's field takes keys.

**Transitions**

| State | Event | Next state | Effects |
|---|---|---|---|
| idle | `flagsChanged`, flags equal the pair | held | `.began` |
| idle | `flagsChanged`, flags a strict superset of the pair | waiting | — |
| idle, waiting | `flagsChanged`, flags disjoint from the pair | idle | — |
| waiting | `flagsChanged`, anything else | waiting | — |
| held | `flagsChanged`, flags equal the pair | held | — (the monitor and the poll may both report it) |
| held | `flagsChanged`, flags the pair and Shift, with `shiftMayJoin` | held | — |
| held | `flagsChanged`, any other flags a superset but not equal | waiting | `.interrupted` |
| held | `flagsChanged`, flags not a superset | idle | `.ended` |
| held | `keyDown()` | waiting | `.interrupted` |
| idle, waiting | `keyDown()` | unchanged | — |

Letting go of one modifier and pressing it again while the other stays down gives `.ended`, then `.began`.

**Invariants**

- It begins only on exactly the pair, in either order. Checked by: `testBeginsOnExactlyControlAndOptionInEitherOrder`.
- A key or another modifier ends it until the pair is released. Checked by: `testAKeyEndsItUntilTheModifiersAreLetGo`, `testAnotherModifierJoiningInterruptsItUntilTheModifiersAreLetGo`.
- Two reports of the same flags give one change. Checked by: the equal-flags return at `ModifierChord.swift`.

**Late and concurrent answers**

- The monitor and the 50 ms poll can both report one flag change: the second returns no change, `ModifierChord.swift`.

### ModifierChord (implicit)

Owner: `ModifierChord.swift`. Tests: none.

Owns a `HeldChord`, the modifier tap (`FlagsTap`, or the key monitors without it) and a poll that detects a key pressed during the chord. `LiveInk.makeChord` creates it and `LiveInk.takeChord()` replaces it.

**States**: `chord`, `flagsTap` (or the key monitors), `keyWatch: Timer?`, `beganAt` (set only from a tap or monitor event), `keyRead` (a key went down since the chord began, read at a poll), `lastFieldKey` (when the note's field last took a key, nil with no `LiveKeyTap`). A key the field took does not count as one that went down. The states: not held (no `keyWatch`), held (`keyWatch` running).

**Transitions**

| State | Event | Next state | Effects |
|---|---|---|---|
| not held | tap or monitor `flagsChanged` giving `.began` | held | `keyWatch` created (`apply`), `beganAt` set |
| held | tap or monitor `flagsChanged` giving `.ended` or `.interrupted` | not held | `keyWatch` invalidated first |
| held | 50 ms `checkKeys` reads a key down, first time | held | `keyRead` set; the chord ends one poll later, so a hotkey on the chord's own modifiers has had its press |
| held | `checkKeys` reads a key down with `keyRead` set or with other modifiers, or a `flagsChanged` event with `keyRead` set, or with other modifiers after a key went down | not held | `HeldChord.keyDown()` ends the chord as cut short; changes go to `apply` |
| held | 50 ms `checkKeys` reads only flags | not held or held | `keyRead` cleared; `HeldChord.flagsChanged`; changes go to `apply` |
| held | `cutShort()`: the note's list of targets opens | waiting | as a key: `.interrupted` |
| held | `lastFieldKey` set to nil | held | `beganAt` moves past the field's last key, so that key does not end the chord now |
| not held | `checkKeys` | — | the poll does not run |

**Invariants**

- The poll timer runs exactly while the chord is held. `apply` invalidates it before every change and creates it only on `.began`. Checked by: nothing.
- The poll never produces `.began`, so `beganAt` always comes from a tap or monitor event. Checked by: nothing.

**Late and concurrent answers**

- Object teardown: `isolated deinit` invalidates the timer, `ModifierChord.swift`.
- The URL commands `live-ink-chord-down` and `live-ink-chord-up` (debug only, `AppDelegate.swift`) call `chordChanged` directly. The real `ModifierChord` never sees `.began`, so it has no `keyWatch` and nothing ends the inking ([hand-10](plausible-findings-requests-to-live-ink.md#hand-10)).

### LiveKeyTap (explicit)

Owner: `LiveKeyTap.swift`. Tests: `LiveKeyTapTests` for `FieldKeys`; none for the tap or `LiveInk.holdKeyTap`.

Takes the chord's modifiers off each key typed while the note has the keys. `FieldKeys` is the pure part. Its rules are in `docs/live-ink-typing.md`.

**States**: off (`LiveInk.keyTap` nil), on, ended (`LiveInk.keyTapEnded`, off until the chord begins again).

**Transitions**

| State | Event | Next state | Effects |
|---|---|---|---|
| off | before a wait of the main run loop, or as the note takes the keys: the note's window is the key window or its list is up, `chord.isAnyDown`, and the note opened in this hold or the hold has drawn | on | the tap is made; `chord.lastFieldKey` set |
| off | the same, and macOS refuses the tap | ended | log |
| on | the note is about to give the keys back, or before a wait: the note has no keys and no list up, or `chord.isAnyDown` is false | off | `chord.lastFieldKey` nil, tap disabled, its port closed 1 s later |
| on | an event with both modifiers up; the keyboard read as up for 1 s; macOS turned the tap off | ended | the tap disables itself on its own thread, then as above on the main thread |
| off, on | Esc cancels the hold | ended | as above before the next wait |
| ended | `.began` | off | — |

**Invariants**

- A key is passed on once, in its order, whatever `FieldKeys` decides. Checked by: the callback's one return, which nothing tests.
- Once `FieldKeys.isOver`, no key is changed. Checked by: `testEveryKeyIsLeftAloneOnceTheChordIsLetGo`.

**Late and concurrent answers**

- Another app takes the keys while a chord's modifier is down: until the main thread hears of it, a key with the chord's modifiers still loses them, whatever app gets it.

### LiveInk inking lifecycle (implicit)

Owner: `LiveInk+Inking.swift` (`chordChanged`) (`startInking`) (`stopInking`) (`finishInking`). Tests: none.

Decides when the screen takes ink, and what happens to the ink when the hand lets go. Driven by `ModifierChord`, the debug URL commands, and the stack and system events listed below.

**States**: the properties below form the state.

- `isInking` (`LiveInk.swift`): the chord is held, and the tap and overlays are up.
- `inking: [Surface]`: the surfaces taking presses, fixed by `startInking`. A surface is one overlay window on one screen of one Space.
- `tap: LiveInkTap?`, `pressedSurface`.
- `fieldTimer`, `chordShowsField`: the pointer field and listening start together at the first stroke movement or after `ui.liveInkFieldDelay`.
- `releaseWatch: Timer?`: non-nil means the chord was let go mid-stroke and the button is awaited.
- `inkings: Int`: counts inkings. `menusWaiting: (inking: Int, noteWasUp: Bool)?`: the inking whose note waits for open menus to close, and whether a note was up then.
- `chordInterrupted`, `drewWhileInking`.
- `strokeBegan`, `strokeScreenDiagonal`: scratch for the stroke in progress.
- `overMenus`, `pinsAfterMenus`, each overlay's `keptAboveMenus`.
- `preview`, `justPicked`: hover preview.
- `hold`, `holdTimer`: the ink pending until the pen holds still ([live-ink-hold](live-ink-hold.md)).

Derived states:

- Idle: `!isInking`, `releaseWatch == nil`, `inking` empty.
- Inking: `isInking`, tap up (or refused), field timer pending or `chordShowsField`.
- Stroking: Inking and some `inking` overlay `isTracking`.
- ReleasePending: `isInking && releaseWatch != nil` (chord up, button down).
- MenuWait: `!isInking && menusWaiting?.inking == inkings` (chord up, an open menu is being closed, ink kept above menus).
- Settled: `!isInking`, nothing pending. Idle and Settled differ only in history.

**Transitions**

| State | Event | Next state | Effects |
|---|---|---|---|
| any | `.began` and `mayInk()` false | unchanged | log only; `HeldChord` stays held |
| Idle, Settled, MenuWait | `.began` | Inking | `ownMenus.close()` (Vignette's own open menu, `LiveMenus.Own`), `chordInterrupted=false`, `listening?.pressedAgain()`, then `startInking`: `inkings += 1`, `FocusReturn.sessionStarting`, `drewWhileInking=false`, `releaseWatch=nil`, `inking=activeSurfaces()`, overlays `setInking(true)`, `startTap`, hover, `fieldTimer`. A pending `closeMenus` is dropped by the `inkings` mismatch. |
| Inking, Stroking | `.began` (script, or a re-begin) | same | `startInking` runs again: new `inkings`, timer restarted, tap and `pressedSurface` kept (`startTap` guard) |
| ReleasePending | `.began` | Stroking | `releaseWatch` invalidated; the stroke now ends without ending inking |
| Inking | first non-empty `strokeMoved`, or `fieldTimer` fires | Inking, field shown | `showFieldForChord`: `holdField`, `letGoOfFocus("ink")`, `InkBackdrop.refresh`, `listen()` |
| Stroking | tap `.released` | Inking | overlay `endStroke` → `strokeEnded` → `take`, `liftedWhileHolding`; `strokeBegan=nil` |
| Inking | `.ended` or `.interrupted`, no overlay tracking | Settled or MenuWait | `finishInking` |
| Stroking | `.ended` or `.interrupted` | ReleasePending | `watchRelease` |
| ReleasePending | tap `.released` | Settled or MenuWait | `strokeEnded` → `finishInking` |
| ReleasePending | 50 ms poll finds `!LiveInkTap.isButtonDown` | Settled or MenuWait | `endStroke` on each inking overlay, `finishInking` |
| any inking state | `spaceChanged`, `willSleep`, `sessionDidResignActive`, `screensChanged` with a changed inking frame, `takeChord()` | Settled | `cutInkingShort`: `closeNote` if by the pointer, `stopListening`, `stopInking`. Stroke dropped (`cancelStroke`), no note ([hand-6](plausible-findings-requests-to-live-ink.md#hand-6)) |
| any inking state | `standAside()` (from `ThumbnailController.onTakesScreen`) | Settled | note hidden (closed if by the pointer), `stopListening`, `stopInking`. No note for ink drawn this hold ([hand-6](plausible-findings-requests-to-live-ink.md#hand-6)) |
| any inking state | Esc (`cancelHold`), or `.interrupted` while Esc is down | Settled | `stopListening`, `stopInking("esc")` (pending ink taken back), the hold's joined ink removed with the fade, a note opened in the hold closed, `FocusReturn.restore` unless the note has the keys. No note, no ask. The chord's later `.ended` is ignored |
| any inking state | `setOn(false)` | Settled | `stopInking`, everything torn down |
| Idle, Settled, MenuWait | `.ended` or `.interrupted` | — | ignored by `guard isInking` |
| `finishInking` | no open menus | Settled | `pinOverMenus`, `settleInking(opensNote)` |
| `finishInking` | open menus and `opensNote` | MenuWait | surfaces kept at `.screenSaver`; `closeMenus` after the glance or `revealLimit` (0.8 s) |
| MenuWait | first `closeMenus` caller | Settled | `LiveMenus.close`, `pinOverMenus`, then `settleInking(opensNote:, takingKeys:)`, with `opensNote` false when a note was up and is gone, asked from or closed during the wait; stops early if `!isOn`; no note if `!mayInk()` ([hand-6](plausible-findings-requests-to-live-ink.md#hand-6)) |
| MenuWait | second `closeMenus` caller | — | ignored: `menusWaiting == nil` |
| any inking state | a display is added | unchanged | `inking` was fixed at `startInking`; the tap swallows clicks on the new display ([hand-12](plausible-findings-requests-to-live-ink.md#hand-12)) |
| MenuWait | `LiveMenus.close` runs | unchanged | Accessibility reads on the main thread ([hand-13](plausible-findings-requests-to-live-ink.md#hand-13)) |

`finishInking` first commits the pending ink when `chordInterrupted`, and `stopInking` takes back what is left. With ink taken back and no note, listening stops. It then sets `opensNote` to `noteHangsAtPointer || heardWords` with no new ink, else `drewWhileInking || listening != nil || heardBeforeNote != nil || !chordInterrupted`.

**Invariants**

- The tap exists only while inking. Checked by: `stopInking` → `stopTap` (`LiveInk+Inking.swift`, `LiveInk+Tap.swift`).
- Inking never covers the stack or the annotator. Checked by: the `mayInk()` gate at `.began` and `standAside()` mid-ink.
- A chord let go mid-stroke keeps the overlays raised until the button is up. Checked by: `watchRelease`.
- Ink no ask has been about always has its note. Checked by: nothing; cut-short inking breaks it ([hand-6](plausible-findings-requests-to-live-ink.md#hand-6)).
- No frame shows two copies of a mark handed from a surface to its window. Checked by: `LiveMarksLayer.handOff`, nothing tests it.
- A surface exists only while it has marks, is inking or holds the note. Checked by: `closeEmpty`.

**Late and concurrent answers**

- A press again before the button came up: `releaseWatch` invalidated, `LiveInk+Inking.swift`.
- A stale menu closer from an earlier inking: dropped by `menusWaiting?.inking == inking, inkings == inking, !isInking`, and again in the closure.
- The two menu-close triggers (the glance `Task` and the 0.8 s `asyncAfter`) run one close: `menusWaiting = nil` after the first.
- A stroke's release after the chord was let go: `chordChanged(.ended)` checks `inking.contains(where: \.overlay.isTracking)`.
- `stopInking` always invalidates `releaseWatch`, `fieldTimer` and `holdTimer`, takes back the pending ink and resets `chordShowsField`.
- A tap hand-off queued before `stopTap`: dropped by `source != nil` (`LiveInkTap.swift`); `pressedSurface = nil` in `stopTap`; `inking` is empty so `under()` finds nothing.
- `setOn(false)` does not clear `menusWaiting`, `fieldTimer` or `releaseWatch` unless inking was on; a pending `closeMenus` after off cancels the menus before it checks `isOn`.

### LiveInk stroke (implicit)

Owner: `LiveInk+Inking.swift` (`strokeMoved`) (`strokeEnded`); overlay side `LiveInkOverlay.Canvas` (`LiveInkOverlay+Canvas.swift`). Tests: `LiveInkTests` covers `InkStroke` classification and `markToErase` only.

One press-drag-release on an inking overlay. The canvas collects points; `LiveInk` classifies the stroke (`take`) as an ellipse, an arrow, a tap (pick, erase or miss) or nothing. A short press is a tap and erases the mark under it.

**States**: per overlay `stroke: [CGPoint]` (`LiveInkOverlay+Canvas.swift`) and `isTracking = !stroke.isEmpty`. In `LiveInk`: `strokeBegan`, `strokeScreenDiagonal`, `pressedSurface`, `strokeTimes`, `drawingOn`. States: not tracking, tracking.

**Transitions** (`Canvas.take`, `LiveInkOverlay+Canvas.swift`)

| State | Event | Next state | Effects |
|---|---|---|---|
| not tracking | `.moved` | not tracking | `onHover` |
| tracking | `.moved` | tracking | ignored (`guard !isTracking`); hover freezes ([hand-3](plausible-findings-requests-to-live-ink.md#hand-3)) |
| any | `.pressed` | tracking, `[point]` | restarts without ending a stroke already tracking; `onStrokeMoved` ([hand-1](plausible-findings-requests-to-live-ink.md#hand-1)) |
| not tracking | `.dragged`, `.released` | not tracking | ignored |
| tracking | `.dragged` | tracking | append, `onStrokeMoved` |
| tracking | `.released` | not tracking | `endStroke` → `onStroke(points)` → `strokeEnded` |
| tracking | `endStroke()` (from `watchRelease`) | not tracking | `onStroke(points so far)` |
| tracking | `setInking(false)` | not tracking | `cancelStroke` → `onStrokeMoved([])`, no `onStroke`; the stroke is dropped ([hand-1](plausible-findings-requests-to-live-ink.md#hand-1), [hand-6](plausible-findings-requests-to-live-ink.md#hand-6)) |

`strokeMoved` sets `strokeBegan` and `strokeScreenDiagonal` only when `strokeBegan == nil` and `points` is non-empty. Only `strokeEnded` clears them ([hand-1](plausible-findings-requests-to-live-ink.md#hand-1)). A release that the tap did not see reaches neither the app nor the canvas ([hand-2](plausible-findings-requests-to-live-ink.md#hand-2), [hand-3](plausible-findings-requests-to-live-ink.md#hand-3)).

**Invariants**

- A stroke is dropped, never taken, when inking is cut short. Checked by: `cancelStroke` (`LiveInkOverlay+Canvas.swift`).
- `strokeTimes` records `strokeBegan ?? Date()` (`LiveInk.swift`). Checked by: nothing; a stale `strokeBegan` breaks it ([hand-1](plausible-findings-requests-to-live-ink.md#hand-1)).

**Late and concurrent answers**

- `tapped(.dragged)` and `tapped(.released)` guard on `pressedSurface` and `isTracking`, `LiveInk.swift`.
- `strokeEnded` takes the surface weakly.

### LiveInkTap (implicit)

Owner: `LiveInkTap.swift`. Tests: none.

A CGEvent tap, created at the start of inking, that swallows mouse down, drag, up and move events and hands them to the overlays. It exists only while inking. Events arrive on a tap thread and move to the main thread through `DispatchQueue.main.async`.

**States**: off (no object); on (port and source set); on but disabled by the system. Properties: `link.port` and `source` (nil after `stop`), `onTurnedOff`, static `taken` (`last`, `sessionAtStop`).

**Transitions**

| State | Event | Next state | Effects |
|---|---|---|---|
| off | `start` (from `LiveInk.startTap`) | on | tap installed |
| on | mouse event | on | returned nil (swallowed), including a release whose press the tap never saw; handed to main ([hand-2](plausible-findings-requests-to-live-ink.md#hand-2)) |
| on | `.tapDisabledByTimeout` | on | re-enabled on the tap thread, logged; a lost mouse-up leaves the stroke tracking ([hand-3](plausible-findings-requests-to-live-ink.md#hand-3)) |
| on | `.tapDisabledByUserInput` | on but disabled | logged; on main `stoppedTaking()` and `onTurnedOff`, which sets `tapTakesPresses=false` on the inking overlays (`LiveInk.swift`) so the overlays take presses. `LiveInk.tap` stays non-nil until `stopTap`. |
| on | `stop()` (from `LiveInk.stopTap` or `deinit`) | off | port taken first |

**Invariants**

- Exists only while inking. Checked by: `LiveInk.stopInking` → `stopTap`.
- Process exit removes the tap. Checked by: nothing (measured, `docs/live-ink-surfaces.md`).

**Late and concurrent answers**

- `stop` takes the port first, so the callback's disabled-event branch does nothing after it, `LiveInkTap.swift`.
- A hand-off queued behind `stop`: `handOn` guard `source != nil`.
- `info.release()` is queued behind a running callback.
- `link.tap` is weak.
