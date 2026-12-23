# The toolbar and destinations: the target menu

This file continues [The toolbar and destinations: the toolbar](toolbar.md), which has the area's introduction and terms.

### Target menu pick (implicit)

Owner: `AnnotatorToolbar+TargetMenu.swift` (`pressTarget`) (`openTargetMenuFromKeys`) (`showTargetMenu`); `AnnotatorToolbar+TargetPick.swift` (`onPick`); `AnnotatorToolbar.swift` (`onMenuKey`) (`targetMenuImage`); `AnnotatorToolbar+Panel.swift` (the press) (Up or Down); `AnnotatorToolbar+Focus.swift` (Space); `AnnotatorToolbar+AtSearch.swift` (`@`) (`atSearch`). Tests: `ToolbarOfferTests.testAPickInTheTargetsMenuLandsOnlyOnTheImageWhoseMenuItCameFrom`, `testAPickTakesOutTheAtThatOpenedItsMenuOnlyFromTheImageItWasTypedOn`; `SessionMenuSearchTests` for what an `@` does to the words.

A press opens the target menu at once and the keys open it a turn later. A pick is applied one turn later.

**States**: closed; open (modal `NSMenu`, `popUp` has not returned); pick queued.

**Transitions**

| State | Event | Next state | Effects |
|---|---|---|---|
| closed | a press on the target's box or its slop (`targetSlop`), not on the message field, while `model.shown`, the offer offers a target, `!model.sending` and `targetFrame != nil` | open, at once | `ToolbarPanel.sendEvent` calls `pressTarget` before SwiftUI's button sees the press, and the press is not passed on. AppKit's menu tracking has the press: a drag onto a row and a release picks it, and a release with no drag leaves the menu open |
| closed | a press that fails one of those guards | closed | `pressTarget` returns false and the press goes on to the bar |
| closed | Space on the focused target, or Up on the message field's first line or Down on its last | open, one turn later | `openTargetMenuFromKeys` queues `showTargetMenu(fromKeys: true)`, which highlights the first row, the row Return picks |
| closed | an `@` typed in the message field where a word would start, while `model.shown`, the offer offers a target, `!model.sending` and `targetFrame != nil` | open, one run loop turn later | `atSearch` holds its place and image; the panel holds the keys typed until then, which go to the search field. If a guard fails in that turn, `atSearch = nil` and the held keys are typed in the message, but for a Return. If the image changed or the bar left, they are dropped |
| closed | `showTargetMenu` with no target offer or `targetFrame == nil` | closed | refused (`AnnotatorToolbar+TargetMenu.swift`) |
| closed | `showTargetMenu` passes its guard | open | builds an `NSMenu` from `model.listing.sessions`; `model.targetMenuOpened()` records `imageNumber` as `targetMenuImage`; `TargetShade.show(open: true)` darkens the target; `popUp` |
| open | item chosen | pick queued | `TargetMenuActions.pick` (`SessionMenuPicks.swift`) calls `onPick`, which reads `targetMenuImage` and queues a run loop block in the default mode, which runs only after the menu's own event loop |
| open | the menu closes, with a pick or without | closed, or pick queued | `popUp` returns and `TargetShade.show(open: false)` lightens the target |
| open from an `@` | the menu closes without a pick | closed | the `@` and the search's words stay in the message, or the `@` leaves it after Backspace in the empty search; nothing changes once another image is open; `atSearch = nil` |
| pick queued, from an `@` | the block runs | closed | as below, and the `@` leaves the message; `atSearch = nil`. The keys held since the pick are typed in the message, or dropped with a dropped pick |
| pick queued | the block runs | closed | `model.pick(destination)` under `withAnimation`, if `shown` and `imageNumber` still equals the `targetMenuImage` read at the pick; else `[send] pick dropped` |

**Invariants**

- The keys open the menu a turn later so the menu takes keys (comment `AnnotatorToolbar+TargetMenu.swift`). Checked by: nothing.
- A pick belongs to the image the menu opened on. Checked by: `ToolbarOfferTests.testAPickInTheTargetsMenuLandsOnlyOnTheImageWhoseMenuItCameFrom`. `targetFrame` comes from SwiftUI geometry and is never cleared (`AnnotatorToolbar.swift`).
- The target looks pressed exactly while the menu is open, since `popUp` returns only when it closes. Checked by: nothing.

**Late and concurrent answers**

- A `begin` while the menu is open (a block already on the main queue runs during menu tracking, which is one of the run loop's common modes), a `begin` between the pick and the queued block, or a hide: the pick is dropped.
