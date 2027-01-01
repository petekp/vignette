# Live ink: the hand: the chord and inking

Live ink is placing pins on the live screen while a two-modifier chord is held. This area is the hand side: the chord, the inking lifecycle, the event tap that swallows clicks, overlay windows, window tracking, Esc, the focus tour, listening, and the menu hand-off. The presses and the pins they place are in [live-ink-pins](live-ink-pins.md). Asks, notes and responders are in "Live ink: asks and responders".

Almost none of this has an executable contract. `LiveInkTests` covers `HeldChord`, `ListeningEnd` and static helpers, `LivePinsTests` covers `LivePins` and `LivePinPress`, and `LiveEscapeTests` covers the pure `LiveEscape.next`. `LiveInkListeningTests` drives `LiveInk` and `LiveListening` with a stand-in transcriber and no microphone. `LiveInkOverlayTests` covers when an overlay takes the pointer.
### HeldChord (explicit)

Owner: `ModifierChord.swift`. Tests: `LiveInkTests.testBeginsOnExactlyControlAndOptionInEitherOrder`, `testAKeyEndsItUntilTheModifiersAreLetGo`, `testLettingGoOfTheRestOfALargerChordDoesNotBeginIt`, `testAnotherModifierJoiningInterruptsItUntilTheModifiersAreLetGo`, `testDoesNotBeginWithAnotherModifierHeld`, `testIgnoresFlagsThatAreNotModifiers`, `LiveKeyTapTests.testShiftMayJoinTheChordOnlyWhileTheFieldHasTheKeys`, `testTheChordIsPartlyDownFromWhenItBeginsUntilBothItsModifiersAreUp`.

A pure value that turns modifier flags and key presses into `Change`s: `.began`, `.ended`, `.interrupted`. `ModifierChord` feeds it.

**States**: idle (`isHeld` false, `waitingForRelease` false), held (`isHeld`, `ModifierChord.swift`), waiting-for-release (`waitingForRelease`). Waiting means the chord was broken and the pair must be fully released before it can begin again. Beside these, `isAnyDown` is set by `.began` and cleared once the flags are disjoint from the pair, and `shiftMayJoin` is set by `LiveInk.holdKeyTap` while the note's field takes keys or keys wait for it.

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

Owner: `ModifierChord.swift`. Tests: `ModifierChordTests`.

Owns a `HeldChord`, the tap that hears the modifiers and the keys (`LiveListeningTap`, or the key monitors, which hear only the modifiers, without it) and a poll that detects a key the tap did not hear. `LiveInk.makeChord` creates it and `LiveInk.takeChord()` replaces it.

**States**: `chord`, `tap` (or the key monitors), `keyWatch: Timer?`, `beganAt` (set only from a tap or monitor event), `keyRead` (a key went down since the chord began, read at a poll), `lastFieldKey` (when a key typed for the note's field last went down, nil with no `LiveKeyTap`). Such a key does not count as one that went down. The states: not held (no `keyWatch`), held and waiting (`keyWatch` running).

**Transitions**

| State | Event | Next state | Effects |
|---|---|---|---|
| not held | tap or monitor `flagsChanged` giving `.began` | held | `keyWatch` created (`watchKeyboard`), `beganAt` set |
| held | tap or monitor `flagsChanged` giving `.ended` or `.interrupted` | not held, or waiting | |
| waiting | `flagsChanged` or `checkKeys` finds the modifiers up | not held | a release macOS never told of too |
| held | the tap hears a key but Esc or Undo's, after `beganAt` and `lastFieldKey` | waiting | `cutShort()`: `.interrupted` |
| held | 50 ms `checkKeys` reads a key down, first time | held | `keyRead` set; the chord ends one poll later, so a hotkey on its modifiers has had its press |
| held | `checkKeys` reads a key down with `keyRead` set or with other modifiers, or a `flagsChanged` event with `keyRead` set, or with other modifiers after a key went down | not held | `HeldChord.keyDown()` ends the chord as cut short; changes go to `apply` |
| held | 50 ms `checkKeys` reads only flags | not held or held | `keyRead` cleared; `HeldChord.flagsChanged`; changes go to `apply` |
| held | `cutShort()`: the note's list of targets opens | waiting | as a key: `.interrupted` |
| held | `lastFieldKey` set to nil | held | `beganAt` moves past the field's last key, which then ends nothing |

**Invariants**

- The poll timer runs exactly while `HeldChord.needsRelease`: `chord`'s `didSet` starts and stops it. Checked by: `ModifierChordTests`.
- The poll never produces `.began`, so `beganAt` always comes from a tap or monitor event. Checked by: nothing.

**Late and concurrent answers**

- Object teardown: `isolated deinit` invalidates the timer, `ModifierChord.swift`.
- The URL commands `live-ink-chord-down` and `live-ink-chord-up` (debug only, `AppDelegate.swift`) call `chordChanged` directly. The real `ModifierChord` never sees `.began`, so it has no `keyWatch` and nothing ends the inking.

### LiveKeyTap (explicit)

Owner: `LiveKeyTap.swift`, `LiveFieldKeys.swift`, `LiveWaitingKeys.swift`, driven by `LiveInk+KeyTap.swift`. Tests: `LiveKeyTapTests` for `FieldKeys` and `WaitingKeys`, `LiveKeyTapPassTests` for what the tap passes on; none for `LiveInk.holdKeyTap`.

Keeps the keys typed after a press until the field it opens has the keys, and takes the chord's modifiers off each key typed while the note has them. `WaitingKeys` and `FieldKeys` are the pure parts. Its rules are in `docs/live-ink-typing.md`.

**States**: off (`LiveInk.keyTap` nil), passing (each key goes on unchanged), field (`fieldTakesKeys`: a key loses the chord's modifiers), ended (`LiveInk.keyTapEnded`, off until the chord begins again). Beside passing and field, waiting (`isWaiting`): a press has keys not placed yet, and no key reaches either.

**Transitions**

| State | Event | Next state | Effects |
|---|---|---|---|
| off | `startInking`, or before a wait of the main run loop with the note taking keys as below | passing | the tap is made; `chord.lastFieldKey` set |
| off | the same, and macOS refuses the tap | ended | log |
| passing | before a wait, or as the note takes the keys: the note's window is the key window or its list is up, `chord.isAnyDown`, and the hold placed or opened a pin, or pressed on the field (`holdUsesNote`) | field | log |
| field | the note is about to give the keys back, or before a wait: the note has no keys and no list up | passing | log |
| passing, field | `LiveInkTap` takes a press, or the overlay does without it | waiting | `WaitingKeys.pressed`; on the tap's thread for the first |
| waiting | another press | waiting | the earlier keys go into their own pin's field, or its words while a menu closes; the keys after it wait for it alone |
| waiting | a key the field has no use for, nor Vignette's menu for a ⌘ key (`UnusedFieldKeys`) | waiting | it goes on at once, to the app in front |
| waiting | before a wait: no press under way, no menu closing, and the note has the keys | field, or passing with the chord up | `typeWaitingKeys`: the keys go into the field, in order |
| waiting | before a wait: the same without the keys | passing | the keys go back to the app in front, and the chord is cut short; with a menu still open over a comment, they go into its words |
| waiting | `WaitingKeys.limit` since the button came up | passing | the same, on the tap's thread |
| waiting | Esc | passing | the keys go with the press or the pin |
| passing, field | before a wait: not inking, no key waiting, and the note has no keys or `chord.isAnyDown` is false | off | `chord.lastFieldKey` nil, tap disabled, its port closed 1 s later |
| passing, field | an event with both modifiers up; the keyboard read as up for 1 s | off or ended before the next wait, unless inking | `FieldKeys.isOver`: every key is left alone |
| any on | macOS turned the tap off | ended | keys that wait go back to the app in front |
| off, on | Esc cancels the hold | ended | as above before the next wait |
| ended | `.began` | off, then as `startInking` | — |

**Invariants**

- A key goes to one place, once: the field, the app in front, or nowhere with what Esc took back. The field's keys keep their order, and so do the ones that go back. Checked by: `testKeysWaitFromThePressUntilTheFieldHasTakenThemAllInOrder`, `testAPressThatOpensNoFieldGivesItsKeysBackOnce`, `testAKeyTypedWhileOthersGoBackFollowsThem`, and for what the callback passes on, `LiveKeyTapPassTests`.
- A repeat or a release goes where its press went. Checked by: `testTheRepeatsAndTheReleaseOfAKeyGoWhereItsPressWent`, `testTheReleaseOfAKeyTheFieldTookNeverGoesBackAlone`.
- Once `FieldKeys.isOver`, no key is changed. Checked by: `testEveryKeyIsLeftAloneOnceTheChordIsLetGo`.

**Late and concurrent answers**

- Another app takes the keys while a chord's modifier is down: until the main thread hears of it, a key with the chord's modifiers still loses them, whatever app gets it.
- A press the pointer's tap counted and its `stop` dropped: `hearEveryPress` counts it as heard once the tap's thread has finished its last callback, so its keys are placed then.
- A field that opens after the limit: the keys have gone back, and it gets what is typed from then on.

### LiveInk inking lifecycle (implicit)

Owner: `LiveInk+Inking.swift` (`chordChanged`) (`startInking`) (`stopInking`) (`finishInking`). Tests: none.

Decides when the screen takes presses, and what happens to the comment field when the hand lets go. Driven by `ModifierChord`, the debug URL commands, and the stack and system events listed below.

**States**: the properties below form the state.

- `isInking` (`LiveInk.swift`): the chord is held, and the tap and overlays are up.
- `inking: [Surface]`: the surfaces taking presses, fixed by `startInking`. A surface is one overlay window on one screen of one Space.
- `tap: LiveInkTap?`, and `press`, the press under way ([live-ink-pins](live-ink-pins.md)).
- `cursorTimer`, `chordShowsCursor`: the Comment cursor and listening start together at the first press or after `ui.liveInkFieldDelay`.
- `releaseWatch: Timer?`: non-nil means the chord was let go during a press and the button is awaited.
- `inkings: Int`: counts inkings. `menusWaiting: MenusWait?`: the field waits for open menus to close, with whether it waits for a pin (`isForPin`), whether a note was up then (`noteWasUp`) and whether the close has begun (`isClosing`).
- `chordInterrupted`, and `holdUsesNote`: this hold placed or opened a pin, or pressed on the field.
- `overMenus`, `pinsAfterMenus`, each overlay's `keptAboveMenus`.
- `preview`: the answer's mark a click would pick, shown as the person's ink.

Derived states:

- Idle: `!isInking`, `releaseWatch == nil`, `inking` empty.
- Inking: `isInking`, tap up (or refused), cursor timer pending or `chordShowsCursor`.
- Pressing: Inking and `press != nil`.
- ReleasePending: `isInking && releaseWatch != nil` (chord up, button down).
- MenuWait: `menusWaiting != nil` (an open menu is being closed, its pin kept above it), with the chord held or up.
- Settled: `!isInking`, nothing pending. Idle and Settled differ only in history.

**Transitions**

| State | Event | Next state | Effects |
|---|---|---|---|
| any | `.began` and `mayInk()` false | unchanged | log only; `HeldChord` stays held |
| Idle, Settled | `.began` | Inking | `ownMenus.close()` (Vignette's own open menu, `LiveMenus.Own`), `chordInterrupted=false`, `listening?.pressedAgain()`, then `startInking`: `startTap`, `inkings += 1`, `FocusReturn.sessionStarting`, `holdUsesNote=false`, a new `menuLook`, `releaseWatch=nil`, `inking=activeSurfaces()`, `sharePresses`, overlays `setInking(true)`, hover, `cursorTimer`. A menu wait goes on. |
| Inking, Pressing | `.began` (script, or a re-begin) | same | `startInking` runs again: new `inkings`, timer restarted, tap, `press` and `holdUsesNote` kept |
| ReleasePending | `.began` | Pressing | `releaseWatch` invalidated; the press now ends without ending inking |
| Inking | the first press, or `cursorTimer` fires | Inking, Comment cursor shown | `showCursorForChord`: `holdCursor`, `letGoOfFocus("ink")`, `InkBackdrop.refresh`, `listen()`. A turn later, with no press or note, `NoteAhead.show` |
| Pressing | tap `.released` | Inking, or MenuWait over a menu | `released`: a pin placed or opened, and the field on it |
| Inking | `.ended` or `.interrupted`, no press under way | Settled or MenuWait | `finishInking` |
| Pressing | `.ended` or `.interrupted` | ReleasePending | `watchRelease` |
| ReleasePending | tap `.released` | Settled or MenuWait | `released`, `finishInking` |
| ReleasePending | 50 ms poll finds `!LiveInkTap.isButtonDown` | Settled or MenuWait | `released` at the last point heard, `finishInking` |
| any inking state | `spaceChanged`, `willSleep`, `sessionDidResignActive`, `screensChanged` with a changed inking frame, `takeChord()` | Settled | `cutInkingShort`: `closeNote` if by the pointer, `stopListening`, `stopInking`. The press is dropped (`cancelPress`). The pins and a field on one stay |
| any inking state | `standAside()` (from `ThumbnailController.onTakesScreen`) | Settled | note hidden (closed if by the pointer), `stopListening`, `stopInking`. The field comes back with its pin (`bringNoteBack`) |
| any inking state | Esc with nothing left but the hold (`cancelHold`), or `.interrupted` while Esc is down | Settled | `stopListening`, `stopInking("esc")`, a note by the pointer closed, `FocusReturn.restore` unless the field has the keys. The chord's later `.ended` is ignored |
| any inking state | `setOn(false)` | Settled | `stopInking`, everything torn down |
| Idle, Settled | `.ended` or `.interrupted` | — | ignored by `guard isInking` |
| `placePin`, `openField(on:)`, a press on the field, or `finishInking` with a field to open | a window over every app's that may hold a menu or covers one of the person's pins (`windowsToAwait`) | MenuWait | the pin stays on the screen's surface; `closeMenus` after the glance or `revealLimit` (0.8 s). A pin placed meanwhile starts the wait again |
| `finishInking` | no such window, no wait | Settled | `pinOverMenus`, `settleInking(opensNote)` |
| `finishInking` | MenuWait | MenuWait | surfaces kept at `.screenSaver`; the wait opens the field |
| MenuWait | first `closeMenus` caller | Inking or Settled | waits 50 ms at a time while a press is under way; `LiveMenus.close`, `pinOverMenus`, then `showNote` with the chord held, else `settleInking(opensNote:, takingKeys:)`, with `opensNote` false when the note that was up, or the pin the field waited for, is gone; stops early if `!isOn`; if `!mayInk()` no field opens, and one already up stays on its own pin |
| MenuWait | second `closeMenus` caller | — | ignored: `isClosing`, or another wait has begun |
| any inking state | a display is added | unchanged | `inking` was fixed at `startInking`; the tap swallows clicks on the new display |
| MenuWait | `LiveMenus.close` runs | unchanged | Accessibility reads on the main thread |

`finishInking` sets `opensNote` to `noteHangsAtPointer || heardWordsForNoPin` with no pin open. With one open it is true when the hold used the note, or when the note is up and no key cut the chord short.

**Invariants**

- `SetsCursorInBackground` is on only while inking with a working tap, and until a screenshot's picker starts. Checked by: `stopInking` and `onTurnedOff` → `letGoOfCursor`, `holdCursor`'s guard, and `LiveInkCursor.hold`'s watch.
- The tap exists only while inking. Checked by: `stopInking` → `stopTap` (`LiveInk+Inking.swift`, `LiveInk+Tap.swift`).
- Inking never covers the stack or the annotator. Checked by: the `mayInk()` gate at `.began` and `standAside()` mid-ink.
- A chord let go during a press keeps the overlays raised until the button is up. Checked by: `watchRelease`.
- An unsent pin keeps its words with no field open. Checked by: `LivePinsTests`.
- Every frame shows a pin handed from a surface to its window. Checked by: `PinHandOff` ([live-ink-pins](live-ink-pins.md)).
- A surface exists only while it has marks, is inking, holds the note or is handing a pin to its window. Checked by: `closeEmpty`.

**Late and concurrent answers**

- A press again before the button came up: `releaseWatch` invalidated, `LiveInk+Inking.swift`.
- A stale menu closer: dropped by `menusWaiting === wait`, and again in the closure.
- The two menu-close triggers (the glance `Task` and the 0.8 s `asyncAfter`) run one close: `wait.isClosing` after the first.
- A press's release after the chord was let go: `chordChanged(.ended)` checks `press`.
- `stopInking` always invalidates `releaseWatch` and `cursorTimer`, drops the press, resets `chordShowsCursor` and hides the field (`NoteAhead.hide`).
- A tap hand-off queued before `stopTap`: dropped by `source != nil` (`LiveInkTap.swift`).
- `setOn(false)` does not clear `menusWaiting`, `cursorTimer` or `releaseWatch` unless inking was on; a pending `closeMenus` after off cancels the menus before it checks `isOn`.

### LiveInkTap (implicit)

Owner: `LiveInkTap.swift`. Tests: none.

A CGEvent tap that swallows the pointer's events, scrolls and trackpad gestures, and hands the left button's and the moves to `LiveInk` on the main thread.

**States**: off (no object); on (port and source set); on but disabled by the system. Properties: `link.port` and `source` (nil after `stop`), `takesPresses` (false once turned off), `onTurnedOff`, static `taken` (`last`, `sessionAtStop`).

**Transitions**

| State | Event | Next state | Effects |
|---|---|---|---|
| off | `start` (from `LiveInk.startTap`) | on | tap installed |
| on | mouse event | on | returned nil (swallowed), as is a release whose press the tap never saw; the left button's press makes `LiveKeyTap` keep the keys after it |
| on | `.tapDisabledByTimeout` | on | re-enabled on the tap thread, logged; a lost mouse-up leaves the press under way |
| on | `.tapDisabledByUserInput` | on but disabled | logged; on main `stoppedTaking()`, `takesPresses=false` and `onTurnedOff`: the overlays take the pointer until inking ends (`sharePresses`), and `letGoOfCursor`. `LiveInk.tap` stays non-nil until `stopTap`. |
| on | `stop()` (from `LiveInk.stopTap` or `deinit`) | off | port taken first |

**Invariants**

- Exists only while inking. Checked by: `LiveInk.stopInking` → `stopTap`.
- The overlays take the pointer only while inking with no tap. Checked by: `LiveInkOverlayTests`.
- Process exit removes the tap. Checked by: nothing (measured, `docs/live-ink-surfaces.md`).

**Late and concurrent answers**

- `stop` takes the port first, so the callback's disabled-event branch does nothing after it, `LiveInkTap.swift`.
- A hand-off queued behind `stop`: `handOn` guard `source != nil`.
- `info.release()` is queued behind a running callback.
- `link.tap` is weak.
