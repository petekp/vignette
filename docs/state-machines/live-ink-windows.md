# Live ink: the hand: the windows marks are pinned to

This file continues [Live ink: the hand: the chord and inking](live-ink-inking.md), which has the area's introduction and terms.

### LiveWindows Tracked (implicit)

Owner: `LiveWindows.swift` and `LiveWindows+Tick.swift`; per window `Tracked`; `update`. Tests: `LiveInkTests` covers `fits` (`testAMarkPastAShrunkWindowsEdgeNoLongerFits`, `testAnArrowFitsByItsHeadNotItsTail`, `testAReplyHangingPastTheWindowStillFits`); `LiveWindowsLiftTests` covers when an overlay lifted as the keys go back, as its app comes forward, while nothing covers its window, or over live ink's veil goes back down.

Pins marks to the windows they were drawn on, so marks move, fade and leave with the window. A display link drives it: 10 Hz when idle (8 to 15), and the display's rate from the moment something may move a window (`activeUntil`). While a popover goes along with a moving box, an idle tick looks only once it has stood still for 0.05 s (`noteMovedAt`), unless some window's app does not say when it moves (`tellsOfMoves`).

**States**: per window `frame`, `onScreen`, `showFrom`, `lift`, `minimisingSince`, `pins`, `overlay` with its `cuts` (where the app has a window over its own, `giveWay`). Global: `floatsFrom` (no overlay floats for being clear before it), `link`, `monitors`, `observers`, `watchers` (Accessibility, per pid), `activeUntil`, `buttonDown`, `askedForTree`, `spare` (the overlay made ahead during a hold, which no window has yet), `listAtRelease` (the window list while a pin is placed), `hasJustPlaced` (from a placing until the next tick, which reads nothing and clears it), `isTicking` (a tick is under way, so the window list it reads is kept), `tickList` (that list, nil between ticks and after `orderChanged`). Derived: `isAway = minimisingSince != nil || showFrom != nil`. A pin is drawn when `!isAway && !outside`, and shown when drawn and not aside. Window states: on screen, minimising, away (`!onScreen`, overlay ordered out), landing (`showFrom` set), lifted (`lift` set, level 1), clear (lifted because no window covers its marks or popovers: how a window in front rests), gone.

**Transitions** (`update`)

| State | Event | Next state | Effects |
|---|---|---|---|
| on screen | not on screen in the window list | away | `orderOut`. One over the veil sinks first |
| away | on screen again | landing | level `.normal`, order above, `minimisingSince = nil`, `showFrom = now + 0.2`, marks faded to 0 |
| landing | `now >= showFrom` | on screen | `showAgain`: fade to opacity |
| on screen | ⌘M or minimise-button release | minimising | `fadeForMinimise` |
| minimising | still on screen 1 s later | landing | `showFrom = now`, marks back |
| any | frame size changed | same | `fitMarks`, `fitOverlay`; pin `outside` toggles |
| any | frame origin changed | same | overlay `move(over:)` |
| any | its app activated, or the keys go back to it (`keysGoingBack`, front window only) | lifted | level 1 until `Lift.ends` (`keepInPlace`). One that is clear or over the veil stays as it is, and so does one lifted as the keys went back when its app is then activated |
| on screen | no ordinary window covers its overlay or a popover on it with its arrow and shadow (`reach`), the button is up and `floatsFrom` has passed (`floatIfClear`) | clear | level 1, so that a press that raises its window leaves it in front. It goes behind the lifted overlay of a window in front, whose popover may hang over its marks. A child overlay, on a window of Vignette's own, stays a child |
| clear | not in the window list above its window, as after it was ordered in while one Space slid to another (`keepInPlace`) | on screen, then clear | order above, which fetches it to the Space the person is on |
| clear | a window covers any of that `reach` (`keepInPlace`), or is about to: another app comes forward, Vignette does with a titled window of its own over it, a press lands on another window that overlaps it, a key is pressed in its app (`keyPressed`), or its app opens a window or a sheet, as Accessibility says (`sinkClear`) | on screen | level `.normal`, order above, unless the window list now has the window away (`lower`). `sinkClear` sets `floatsFrom` 0.5 s ahead, so that it does not float again before the other window is up |
| on screen, lifted, clear | live ink's veil shows, it holds an unsent pin, and no window covers another of its marks (`riseOverVeil`) | over the veil | level 1, in front of the veil's panel. A child overlay, on a window of Vignette's own, leaves its parent. On one of Vignette's floating windows nothing changes: its overlay is over the panel |
| over the veil | the veil is gone (`sinkFromVeil`), or a window that did not cover its marks as it rose does (`keepInPlace`) | on screen | its window's level, order above, a child again on Vignette's own window (`sink`). Away from the screen, the level only |
| any but away | a sheet, list or popover of its app lies over its overlay, or has gone (`keepInPlace`) | same | `giveWay`: the marks are cut out under it, and a comment or a reply that it or a menu touches goes out of sight, unless the person is using it |
| any | id missing from the window list | gone | `onMoved`, which lifts the veil round their boxes, then overlay closed at once, `onGone(marks)` → `LiveInk.windowClosed`, which keeps the unsent pins with words, the open one and those of an ask under way on the screen |
| any | `pin` of a mark for a window that moved or changed size since the last tick that read | same | `follow`: the window takes the `frame` the mark was placed on, and its other marks go along. A target taken from the window itself (`target(id:)`) has the frame of that last tick |
| last window gone | | link stopped | `stop()` |

**Invariants**

- Marks move with the window, fade as it minimises, go when it closes unless `LivePins.staying(of:asking:)` keeps them, and hide when the window shrinks past the point. Checked by: `fits` tests only; tracking itself has no test (`LiveWindowsLiftTests` covers the lift only).

**Late and concurrent answers**

- `lift` is cleared as the window goes away. One over the veil sinks first.
- A window that opens over a clear overlay with no press, no key and no app coming forward, and that Accessibility does not tell of, is under its marks until the next tick that reads. That is a tenth of a second at rest and 0.125 s at the link's lowest rate, or twice as long just after a placing. The marks of a window that moves, closes or minimises by itself, and that Accessibility does not tell of, are as late.
- Asking for a page tree: deduped by pid, retried when it could not tell, `LiveWindows.swift`.
- The minimise-button Accessibility probe re-looks the window up on main.
- A re-pin to a retired window id makes a fresh `Tracked` and overlay, `retire`, `tracked`. The retired overlay closes once its marks and a popover on it have gone (`NSWindow.popoverLeave`).
