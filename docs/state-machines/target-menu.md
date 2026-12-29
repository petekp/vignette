# The toolbar and destinations: the target menu

This file continues [The toolbar and destinations: the toolbar](toolbar.md), which has the area's introduction and terms.

### Target menu pick (implicit)

Owner: `AnnotatorToolbar+TargetMenu.swift` (`pressTarget`) (`openTargetMenuFromKeys`) (`showTargetMenu`); `AnnotatorToolbar+TargetPick.swift` (`onPick`); `AnnotatorToolbar.swift` (`onMenuKey`) (`targetMenuImage`); `AnnotatorToolbar+Panel.swift` (the press) (Up or Down); `AnnotatorToolbar+Focus.swift` (Space). Tests: `ToolbarOfferTests.testAPickInTheTargetsMenuLandsOnlyOnTheImageWhoseMenuItCameFrom`.

A press opens the target menu at once and the keys open it a turn later. A pick is applied one turn later.

**States**: closed; open (modal `NSMenu`, `popUp` has not returned); pick queued.

**Transitions**

| State | Event | Next state | Effects |
|---|---|---|---|
| closed | a press on the target's box or its slop (`targetSlop`), not on the message field, while `model.shown`, the offer offers a target, `!model.sending` and `targetFrame != nil` | open, at once | `ToolbarPanel.sendEvent` calls `pressTarget` before SwiftUI's button sees the press, and the press is not passed on. AppKit's menu tracking has the press: a drag onto a row and a release picks it, and a release with no drag leaves the menu open |
| closed | a press that fails one of those guards | closed | `pressTarget` returns false and the press goes on to the bar |
| closed | Space on the focused target, or Up on the message field's first line or Down on its last | open, one turn later | `openTargetMenuFromKeys` runs `showTargetMenu(fromKeys: true)` in a run loop block (`NSMenu.openATurnLater`), so the main queue goes on while the menu is open. It highlights the first row, the row Return picks |
| closed | `showTargetMenu` with no target offer or `targetFrame == nil` | closed | refused (`AnnotatorToolbar+TargetMenu.swift`) |
| closed | `showTargetMenu` passes its guard | open | builds an `NSMenu` from `model.listing.sessions`; `model.targetMenuOpened()` records `imageNumber` as `targetMenuImage`; `SessionControlFace.showMenu(open: true)` raises the target's contrast and plays its press; `popUp` |
| open | the words in the menu's search change | open | each row shows the session that is at its place now, and rows are added or taken out only at the end (`SessionMenuRows`); a highlighted row that goes gives the highlight to the search row first; the highlight passes to the best match, or the row an arrow chose while the words start with its title (`SessionMenu.Matches`); the search row with no match, with no word typed or while an input method composes one |
| open | Up or Down with words typed | open | the menu moves its highlight, and that row is the arrow's choice. Up from the first match stays on it |
| open | Return in the search | pick queued, or open when no row matches | the highlighted row is chosen, or, when the pointer cleared the highlight, the arrow's choice, else the best match; the first row with no word typed |
| open | item chosen | pick queued | `TargetMenuActions.pick` (`SessionMenuPicks.swift`) calls `onPick`, which reads `targetMenuImage` and queues a run loop block in the default mode, which runs only after the menu's own event loop |
| open | the menu closes, with a pick or without | closed, or pick queued | `popUp` returns and `SessionControlFace.showMenu(open: false)` gives the target its contrast at rest back, unless the pointer is on it |
| pick queued | the block runs | closed | `model.pick(destination)` under `withAnimation`, if `shown` and `imageNumber` still equals the `targetMenuImage` read at the pick; else `[send] pick dropped` |

**Invariants**

- The keys open the menu a turn later so the menu takes keys (comment `AnnotatorToolbar+TargetMenu.swift`). Checked by: nothing.
- The main queue runs while a menu opened from the keys is open. Checked by: `SessionMenuSearchTests.testTheMainQueueRunsWhileAMenuOpenedATurnLaterIsUp`.
- A pick belongs to the image the menu opened on. Checked by: `ToolbarOfferTests.testAPickInTheTargetsMenuLandsOnlyOnTheImageWhoseMenuItCameFrom`. `targetFrame` comes from SwiftUI geometry and is never cleared (`AnnotatorToolbar.swift`).
- The target looks pressed exactly while the menu is open, since `popUp` returns only when it closes. Checked by: nothing.

**Late and concurrent answers**

- A `begin` while the menu is open (a block already on the main queue runs during menu tracking, which is one of the run loop's common modes), a `begin` between the pick and the queued block, or a hide: the pick is dropped.

### The `@` search

Owner: `FieldAtSearch.open`, one for the message field (`AnnotatorToolbar.search`) and one for live ink's comment field (`LiveNotePopover.search`). Each field is its `AtSearchHost`. `SessionList` (`SessionMenuList.swift`) shows it. The table is the message field's; the comment's differences are under it. Tests: `SessionMenuSearchTests` for `AtSearch`, `SessionMenu.Matches` and the list's place; `ToolbarAtSearchTests.testReturnAfterAnAtsWordsPicksTheHighlightedSessionAndTheNextReturnSends`, `testTabPicksTheHighlightedSessionAndStaysInTheMessageOnlyOnTheImageTheAtWasTypedOn`.

**States**: closed (`open` is nil); a row highlighted; none highlighted. Beside them, `namePending`: the message names a session and its pick waits for the next turn or key. It holds that `@`'s search.

**Transitions**

| State | Event | Next state | Effects |
|---|---|---|---|
| closed | an `@` typed in the message field where a word would start, while `model.shown`, the offer offers a target, the bar has a message field, `!model.sending` and `targetFrame != nil` | none highlighted | the list opens and the target darkens |
| open | the letters after the `@` change | a row highlighted, or none when no session matches or no word is typed | the best match is highlighted, or the row an arrow chose while the words start with its title |
| open | the letters change, or the sessions do, and they name a session (`AtSearch.namedSession`) | `namePending` | the pick is queued for the next turn |
| `namePending` | the next turn, the next key but Esc, or a way of sending | closed | the `@` and the title leave the message, and `model.pick`. While a word is being composed, or the caret is in the title, only sending or Tab picks; the word's end or the caret's move queues it again |
| `namePending` | the words no longer name a session | as before | `namePending` is nil at the next try |
| open | the sessions change (`Model.onSessionsChanged`) | a row highlighted, or none | an `@` alone still has none; the highlighted session keeps the highlight, unless a session whose title is the words is listed and no arrow chose the row; none when it closed |
| a row highlighted | Cmd+Return, Send | closed | the words leave the message, `model.pick`, then `send()` once the offer's destination is the picked session |
| a row highlighted | Return, Shift+Return, the field's own submit, Tab, or a click on a row | closed | the words leave the message, `model.pick`; nothing is sent |
| none highlighted | Return, Shift+Return, Cmd+Return, Send, the field's own submit, Tab | the same | a beep; nothing is picked or sent |
| open | Up, Down | a row highlighted, when there is one | |
| open | Esc, Undo | closed | the message is as it was before the `@`, and nothing is picked |
| open | an arrow past the letters; a press on the message, on the control outside the letters or on the picture; the keys go to another part of the bar; the target's menu opens | closed | the session the letters name in full is picked; otherwise as after Esc |
| open | `AtSearch.ends`; the message changes; another `@`; another app takes the keys; the offer stops offering a target; the bar leaves | closed | the `@` and its letters go into the message, and nothing is picked |
| open | another image | closed | the letters go, and no message takes them |

**In a live comment**

- The letters are typed among the comment's words. A search that a change to them or the caret closed opens again when they match a session with the caret in them (`FieldAtSearch.closed`), and can still name one.
- It opens while the comment is neither sent, closing nor standing aside, and its target's menu is not up (`canSearchFromMessage`).
- A pick is a target picked by hand (`LiveNotePopover.pick`). A row can be an agent that answers on the screen (`SessionMenu.Row.Pick.onScreen`).
- The field losing the keys, and the field moving to another pin, close the list, pick a session named in full, and keep other words (`leavePickingNamed`). New words put in the field close it too (`put`).
- While the sessions are still being listed, a space does not end the search, a title with more words after it picks nothing, and Return or ⌘Return waits (`LiveNotePopover.waitingReturn`) unless an arrow chose the row (`AtSearch.arrowChoseRow`) or the comment has waited 3 s before (`gaveUpOnSessions`). Every session listed, 3 s, or Up or Down right after the Return ends the wait, and so does anything that closes the search (`searchChanged`), so no wait outlives the `@`'s list or the comment. Tests: `LiveNoteAtSearchTests`.
- With the chord held, a press on a row picks it and places no pin (`LiveInk.pressed`). Tests: `LiveNoteAtSearchTests`.

**Invariants**

- While a search is open, no message goes to the session set before. Every way of sending from the bar calls `sendFromMessage`, and Return and the field's own submit only pick (`returnInMessage`). Checked by: `ToolbarAtSearchTests`, for Return, `sendFromMessage` and the field's own submit (`testTheFieldsOwnSubmitPicksTheHighlightedSessionAndATypoIsCorrectedInTheControl`).
- A pick by name takes out only the `@`, the title and the space after it, and leaves the caret among the letters it was among. Checked by: `ToolbarAtSearchTests.testAWholeTitleAndAWordAfterItPickTheSessionAndKeepEveryLetterAndTheCaret`, `testANameWaitsForTheWordBeingComposedAndASessionListedLaterIsNotPicked`.
- After Esc the words name nobody (`FieldAtSearch.end` clears `closed` and `namePending`). Checked by: `ToolbarAtSearchTests.testAPartOfATitleAndTheWordsAfterEscStayPlainWords`.
- A search belongs to the image its `@` was typed on (`AtSearch.messageNumber`). Checked by: `ToolbarAtSearchTests`.
- The list never takes the keyboard. Checked by: `SessionListPanel.canBecomeKey`.
