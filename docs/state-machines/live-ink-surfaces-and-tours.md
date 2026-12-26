# Live ink: the hand: surfaces, tours, listening and windows

This file continues [Live ink: the hand: the chord and inking](live-ink-inking.md), which has the area's introduction and terms.

### Overlay surfaces (implicit)

Owner: `LiveInk.swift` (`activeSurfaces`); `LiveInk+Screens.swift` (`closeEmpty`, `screensChanged`); `LiveInkOverlay.swift`. Tests: none.

One overlay window per screen per Space holds the marks and the pointer field. `activeSurfaces` creates them lazily; `closeEmpty` removes those with no marks, unless they take presses, hold the note or still draw a pin on its way to its window (`isHandingOff`).

**States**: `surfaces`, `inking`. Per overlay: `takesInk`, `holdsField`, `keptAboveMenus`, `level` (`raise`, `LiveInkOverlay.swift`: `.screenSaver` while it takes presses, holds the field or is kept above menus, else the resting level), `ignoresMouseEvents = !inking`, `notice`.

**Transitions**

| State | Event | Next state | Effects |
|---|---|---|---|
| none for a screen and Space | `activeSurfaces` | created | overlay made |
| surface | `closeEmpty` | closed | removed from `surfaces` at once; the window closes after `fade` and the field's fade-out (`close(after:)`, `LiveInkOverlay.swift`) |
| surface | `screensChanged` | refitted | `fit(to:)` |
| surface | its display gone | closed with its marks, except the pins `LivePins.staying(of:asking:)` keeps, which move to the nearest screen | `LiveInk+Screens.swift` |

**Invariants**

- An overlay is closed, never ordered out. Checked by: nothing.
- A surface closed by `closeEmpty` is never reused, because it leaves `surfaces` first. Checked by: `closeEmpty`.

**Late and concurrent answers**

- Inking again while a surface fades out: `activeSurfaces` looks only at `surfaces`, so a new overlay is made.
- A fading field on a surface that stays is brought back by `holdField(true)` → `comeUp`, which clears `fadeOut` (`PointerField.swift`).

### Menu hand-off: overMenus and LiveMenus (implicit)

Owner: `LiveInk+Pins.swift` (`placePin`), `LiveInk+HandOff.swift` (`pinOverMenus`), `LiveMenus.swift` (`close`). Tests: none.

A pin placed over an open menu cannot belong to the menu's window. It stays on the surface until the menu closes, then moves onto its window.

**States**: `overMenus`, `pinsAfterMenus`, each overlay's `keptAboveMenus`, `menusWaiting`, `menusStayOpen` (Esc left the menu under a waiting pin open).

**Transitions**

| State | Event | Next state | Effects |
|---|---|---|---|
| inking | a pin is placed over an open menu | pin on the surface | recorded in `overMenus` and `pinsAfterMenus`; the menu wait starts ([live-ink-inking](live-ink-inking.md)) |
| inking ends during the wait | `stopInking(keepingInkAboveMenus: true)` | surfaces kept above menus | level `.screenSaver` |
| menus closed or none | `pinOverMenus` | marks on their windows | a hand-off each ([live-ink-pins](live-ink-pins.md)), then the level drops |

**Invariants**

- `clear()` empties `overMenus` and the emptied surfaces close, `LiveInk.swift`. Checked by: nothing.

**Late and concurrent answers**

- A mark taken off before `pinOverMenus`: filtered by `screenMarks`, `LiveInk.swift`.
- Window gone before `pinOverMenus`: the mark stays on the surface (`windows.target(id:)` is nil).
- `LiveMenus.close` makes up to 81 Accessibility calls per window on the main thread, each with a 0.25 s timeout, `LiveMenus.swift`.

### LiveEscape (explicit) and the Esc hotkey (implicit)

Owner: `LiveEscape.swift` (`next`), `LiveInk+Escape.swift` (`escapeSnapshot`, `holdEscape`, `cancelHold`, `keepEscapeAfterRelease`), `LiveEscapeAfterRelease.swift`. Tests: `LiveEscapeTests` (every test in it).

Esc backs out of live ink a step per press. `LiveEscape.next(Snapshot)` is pure: the step to run, or nil, leaving the key to the app. `escapeKey: (key: HotKey, modifiers: UInt32)?` is held only while a step exists, with the chord's Carbon modifiers while the chord is held, else plain. From any step taken while inking until Esc is up (`escapeRepeats`), `escapeKey` has the chord's modifiers held, `escape()` does nothing and `[state]` `escape` is null. `escapeAfterRelease: LiveEscapeAfterRelease?` is set when `settleInking` leaves a note or an unsent pin, before its words can send, recording `LiveAsks.lastID` (`asksBefore`). It is cleared by a mouse press off the marks, an app's activation (not the keys' return, within `handBackLeeway` of `FocusReturn.handedBackAt`), an ask that fails and gives its pins back (`Effect.returnPins`), the next `startInking`, or `holdEscape` once no note is up, no pin is unsent and `LiveAsks.cancellable(sendsWait:after: asksBefore)` is nil.

**States**: `Snapshot` (`LiveEscape.swift`) in, `Step?` out; and the hotkey, held or not.

**Transitions**

| State | Event | Next state | Effects |
|---|---|---|---|
| `!isOn`, or the stack or the annotator holds the screen, or the note's menu is open | any | no step | Esc goes to the app |
| the button is down in a press (`pressing`) | Esc | step `cancelPress` | the press places nothing and its area goes; the hold goes on |
| a pin waits for a menu to close (`pinWaitsForMenu`) | Esc | step `dropWaitingPin` | that pin goes when it has no words; the field and the other pins stay |
| text is being composed in the field with the keys, the comment's or Reply's (`composing`), and Esc comes without the chord's modifiers (not `escapeKeepsChord`) | Esc | no step | Esc goes to the input method; the one that ends the composition does nothing else |
| the sessions an `@` in the field lists are up (`sessionListOpen`) | Esc | step `closeSessionList` | the list closes, and the `@` and its words leave the field |
| note has keys, or note without keys and `justLetGo` | Esc | step `closeField`, or `takeBackReturn` while a Return waits | the field closes, and its pin goes when it has no words |
| no note, and listening continues after the release (`listeningAfterRelease`) | Esc | step `closeField` | listening stops and its words go |
| no note, an unsent pin Esc does not pass over (`pinsEscPassesOver`), and inking, `justLetGo` or the pointer on such a pin | Esc | step `discardPins` | every such pin goes; an answer's marks they took come back |
| inking (chord held, or a press outliving it), none of the above | Esc | step `cancelHold` | inking and listening stop; a note by the pointer closes; nothing sent |
| note without keys, not `justLetGo` | any | no step | Esc goes to the app |
| Reply field open | Esc | step `closeReplyField` | field closed |
| the pointer is on a mark or `justLetGo`, and an ask is out | Esc | step `cancelAsk`, or `discardAsk` when that ask was sent on release | ask stopped, its pins unsent again with their words; `discardAsk` takes its new pins away and opens no note, as stopping an ask with no pin does |
| the pointer is on a mark, a tour is running | Esc | step `endTour` | tour let go |
| the pointer is on a mark, an answer is up | Esc | step `closeAnswer` | answer closed |
| the pointer is on a mark, and no pin is unsent, in sight or not | Esc | step `clearInk` | the screen is cleared |
| the pointer is not on a mark, none of the steps before the tour apply | Esc | no step | Esc goes to the app |

The order in the table is the order of `next`: when two things are open, the earlier step runs first, one per press. A `CFRunLoopObserver` re-evaluates the hotkey before every wait of the main loop (`LiveInk.swift`). `escape()` recomputes `next` at press time (`LiveInk+Escape.swift`).

**Invariants**

- Esc backs out one step per press, in the order above. Checked by: `LiveEscapeTests.testEscBacksOutOneStepAtATimeInOrder`.
- While the chord is held, the chord does not end on the Esc press before the hotkey runs its step: `ModifierChord.checkKeys` ends the chord one poll after it reads a key, and a modifier change after a key goes down ends it as `.interrupted`, not `.ended`. Checked by: nothing; it reads the HID state.
- The hotkey is held exactly while `next(snapshot)` is non-nil, or an Esc that took a step while inking is still down. Checked by: nothing; `LiveInk` is not constructible in a test.

**Late and concurrent answers**

- Esc pressed just before the key is held: reaches `escape()` through the note's `onEscape`; `escape()` returns without a log when `next` is nil, `LiveInk+Escape.swift`.

### FocusRun, the focus tour (implicit)

Owner: `LiveInk+Focus.swift` (`FocusRun`), `pullFocus`, `nextFocus`, `letGoOfFocus`. Tests: `LiveInkTests.testATourHoldsEachStopForItsSentence` covers only `Focus.holds`.

A focus tour dims a window's other marks and shows an answer's stops one at a time. `pullFocus` is called from the answer code, which is covered in the asks area.

**States**: `focusRun: FocusRun?` with `id`, `ask`, `stops`, `holds`, `window`, `replies`, `index` (-1 until the first stop shows), `timer`, `watch` (event monitors), `origin`. States: none; capturing (`focusRun != nil`, `index == -1`, no monitors); showing(index) (timer and monitors on).

**Transitions**

| State | Event | Next state | Effects |
|---|---|---|---|
| any | `pullFocus` | capturing | prior tour let go; no window → `showUnfocused`, none |
| capturing | capture succeeds | showing(0) | stops get the picture; `nextFocus` |
| capturing | capture fails or no picture | none | `showUnfocused` |
| capturing | `focusRun.id` changed | — | ignored, `guard focusRun?.id == run.id` |
| showing(i) | stop timer | showing(i+1) | previous stop dropped after `Focus.fade * overlap * motionScale` |
| showing(last) | stop timer | none | `letGoOfFocus("read")` |
| showing | key, click, scroll, or pointer beyond `Focus.pointerReach` (120 pt) (`focusHeard`) | none | `letGoOfFocus` |
| capturing | key, click, scroll, pointer | capturing | no monitors yet, so nothing |
| any | Esc `endTour`, `showFieldForChord("ink")`, `removeAnswer`, `setAside`, `endConversation` | none | `letGoOfTour` / `letGoOfFocus` |
| showing | the tour came up while the chord already showed the field, and the person presses again | showing | not ended: the ink-time `letGoOfFocus` runs only when the field was not already shown, and the tap hides events from the monitors |

**Invariants**

- One tour at a time. Checked by: the prior tour let go.
- The stop on screen fades on let-go, and `windows.light` restores the other marks. Checked by: nothing.

**Late and concurrent answers**

- A capture answering after replacement or let-go: run id compare, `LiveInk+Focus.swift`.
- The delayed `dropFocus` after the ids left: harmless, it intersects with `asks.answerMarks`.

### Steps tour (implicit)

Owner: `LiveInk.swift` (properties), `clicked(at:)`, `stopSteps`. Tests: none.

An answer with steps is shown one step group at a time; clicking the target of the shown step advances. Set up in the answer code (asks area).

**States**: `stepClicks` nil (none) or non-nil (running: a global `.leftMouseUp` monitor, `watchStepClicks`); `steps` holds the groups still to show; `stepsAsk`, `stepsWindow`, `stepsOnTheirWindows`, `stepTargets`.

**Transitions**

| State | Event | Next state | Effects |
|---|---|---|---|
| running | click on the shown step | running, or none after the last | `steps.removeFirst()`, `stopSteps` if empty, then after `stepPause` (0.35 s) remove the done marks and show the next group |
| running | click while inking | running | ignored, `guard !isInking` |
| running | second click within `stepPause` | running | picks the same step again, pops another group, schedules a second closure |
| running | Esc `endTour` within `stepPause` | none | `stopSteps`, but the pending closure still draws the next group |

**Invariants**

- A step group that was replaced or removed during the pause does not draw. Checked by: the guard `asks.answer(of: current.id) == id`.

### LiveListening and the transcriber chain (implicit)

Owner: `LiveListening.swift`; `LiveInk+Listening.swift` (`listen`) (`doneListening`) (`stopListening`); `Microphone.swift`; `AppleTranscriber.swift`. Tests: `ListeningEnd`, `SpokenTurns`, `LiveInkListeningTests`.

Captures speech while the chord is held and a short time after, and turns it into the note's words.

**States**: in `LiveInk`: `listening: LiveListening?` (`LiveInk.swift`), `typedOver`, `spokenTurns`, `heardBeforeNote`, `tailMayOpenNote`, `speechProblem`, `emptiedByPick` (nil, waiting, listened). In `LiveListening`: `finishing` (one-way), `end: ListeningEnd`, the 0.1 s timer. `Microphone`: engine, `running`, a shared serial queue. `AppleTranscriber`: `request`, `task`, `latest`, `final`, `waiting`, under one lock. States of a listening: none, starting or listening, finishing (delivered or cancelled).

**Transitions**

| State | Event | Next state | Effects |
|---|---|---|---|
| none | `listen()`, speech on, permission granted, recognizer present | starting | `LiveListening.start`; `typedOver` set |
| none | `listen()`, speech off | none | `speechProblem = nil` |
| none | `listen()`, no permission or no recognizer | none | `speechProblem` set |
| starting, listening | `pressedAgain()` | same | `end.pressAgain()` |
| listening | first words, chord held, no note or menu | same | `showNoteOnTheVoice`: note by the pointer, no keys |
| starting, listening | `released()` | same | `end.release(at:)`; ends 0.3 s later |
| starting, listening | start fails and `!finishing` | none | `failed` → `LiveInk.listening = nil`, `speechProblem = reason` |
| starting, listening | `finish()` (0.1 s timer says `ListeningEnd.isOver`) | finishing | mic stop queued behind start, `transcriber.finish(timeout: 2)`, then `onFinished` |
| starting, listening | `cancel()` (from `stopListening`) | finishing, cancelled | mic stop, `transcriber.cancel()` |
| any but none | `finishForGood()` (`typedInNote`, `endListeningAfterPick`) | finishing | as `finish()`; clears `pressedWhileFinishing` |
| finishing | `finish()`, `cancel()` | — | ignored, `guard !finishing` |
| none, finishing | `listenAfterPick`, a turn after `pickedInNote`: same hold and pin, keys held, field empty | starting, or finishing | `listen()`, or `pressedAgain()` while words are finishing |
| any but none | the field closes, or the picked pin goes, in the hold a pick listened again in | none, or finishing | `endListeningAfterPick` |
| finishing | `pressedAgain()`, `released()` | finishing | a press sets `pressedWhileFinishing`; `listen()` drops it if no words, else a note's `doneListening` listens again |
| finishing | transcriber words | — | dropped, `LiveListening.swift` |
| finishing (finish) | `onFinished`, `LiveInk.listening === listening` | none | `doneListening`: `listening = nil`; no note and no turns → `heardBeforeNote`; words from `tailMayOpenNote`'s tail open it by the pointer; otherwise `heard` gives each pin its words (`spokenTurns`), and `sendSaidPins` runs when `liveInkSendWhenQuiet` (default true), inking is over and every pin in sight, but those in `givenBack`, has only said words |
| finishing | `onFinished` after `stopListening` or a new listening | — | dropped by identity, `LiveInk+Listening.swift` |
| starting | microphone start fails after `finish()` | finishing | the failure is dropped with no `speechProblem` |

**Invariants**

- A stop sent while a start is under way turns the mic off after it is on, and one listening's stop finishes before the next one's start. Checked by: the serial queue in `Microphone.swift`.
- A listening ends just after the chord is let go, and not if the chord is pressed again. Checked by: `testListeningEndsJustAfterTheChordIsLetGo`, `testPressingTheChordAgainKeepsListening`.

**Late and concurrent answers**

- Mic start answering after `finish` or `cancel`: `guard !finishing`, `LiveListening.swift`.
- Words queued before `finishing` was set: re-checked on main.
- `AppleTranscriber.finish` timing out after the real answer: `answer(timedOut:)` no-ops when `waiting` is nil (`AppleTranscriber.swift`); the continuation is taken and cleared under the lock.
- A failed `begin()` cancels the transcriber (`Microphone.swift`), so a later `finish` returns `latest` at once.
- Heard words with no note: `heardBeforeNote` is reset by the next `listen()` and by `stopListening`.
- Permission is read once, synchronously (`SpeechPermission.granted`, `LiveInk+Listening.swift`); no async permission answer reaches live ink.

### LiveWindows Tracked (implicit)

Owner: `LiveWindows.swift` and `LiveWindows+Tick.swift`; per window `Tracked`; `update`. Tests: `LiveInkTests` covers `fits` (`testAMarkPastAShrunkWindowsEdgeNoLongerFits`, `testAnArrowFitsByItsHeadNotItsTail`, `testAReplyHangingPastTheWindowStillFits`); `LiveWindowsLiftTests` covers when an overlay lifted as the keys go back, or as its app comes forward, goes back down.

Pins marks to the windows they were drawn on, so marks move, fade and leave with the window. A display link drives it: 10 Hz when idle, display rate while a window is moving.

**States**: per window `frame`, `onScreen`, `showFrom`, `lift`, `minimisingSince`, `pins`, `overlay`. Global: `link`, `monitors`, `observers`, `watchers` (Accessibility, per pid), `activeUntil`, `buttonDown`, `askedForTree`. Derived: `isAway = minimisingSince != nil || showFrom != nil`. A pin is drawn when `!isAway && !outside`, and shown when drawn and not aside. Window states: on screen, minimising, away (`!onScreen`, overlay ordered out), landing (`showFrom` set), lifted (`lift` set, level 1), gone.

**Transitions** (`update`)

| State | Event | Next state | Effects |
|---|---|---|---|
| on screen | not on screen in the window list | away | `orderOut` |
| away | on screen again | landing | level `.normal`, order above, `minimisingSince = nil`, `showFrom = now + 0.2`, marks faded to 0 |
| landing | `now >= showFrom` | on screen | `showAgain`: fade to opacity |
| on screen | ⌘M or minimise-button release | minimising | `fadeForMinimise` |
| minimising | still on screen 1 s later | landing | `showFrom = now`, marks back |
| any | frame size changed | same | `fitMarks`, `fitOverlay`; pin `outside` toggles |
| any | frame origin changed | same | overlay `move(over:)` |
| any | its app activated, or the keys go back to it while it is frontmost (front window only) | lifted | level 1 until `Lift.ends` (`keepInPlace`) |
| any | id missing from the window list | gone | overlay closed at once, `onGone(marks)` → `LiveInk.windowClosed`, which keeps the unsent pins with words, the open one and those of an ask under way on the screen |
| any | `pin` of a mark for a moved window before the next tick | same | uses the old `frame`, so the mark is displaced for good |
| last window gone | | link stopped | `stop()` |

**Invariants**

- Marks move with the window, fade as it minimises, go when it closes unless `LivePins.staying(of:asking:)` keeps them, and hide when the window shrinks past the point. Checked by: `fits` tests only; tracking itself has no test (`LiveWindowsLiftTests` covers the lift only).

**Late and concurrent answers**

- `lift` left set when the window goes away: heals on the next `keepInPlace` (`Lift.limit`).
- Asking for a page tree: deduped by pid, retried when it could not tell, `LiveWindows.swift`.
- The minimise-button Accessibility probe re-looks the window up on main.
- A re-pin to a retired window id makes a fresh `Tracked` and overlay, `retire`, `tracked`.

### LiveInk.setOn and the chord object (implicit)

Owner: `LiveInk.swift`. Tests: none.

Turns live ink on and off. `isOn` is `chord != nil`.

**States**: `chord: ModifierChord?`, `observers` (screen, Space, sleep, session).

**Transitions**

| State | Event | Next state | Effects |
|---|---|---|---|
| off | `setOn(true)` | on | chord and observers made |
| on | `setOn(false)` | off | `stopInking` if inking, `endConversation`, marks and surfaces dropped, `windows.removeAll` |
| on or off | `setOn` with the same value | — | `guard on != isOn` |
| on | `takeChord()` | on | the chord object replaced; inking cut short |
