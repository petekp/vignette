# The target and its menu

This file covers the toolbar's target and the session menu it opens. The bar is in `annotator-toolbar.md`.

- The session control, here and in a live comment, has no box in any state (Pete, 12-28). Under the pointer its name and
  chevron gain contrast. A press shrinks it to 95% and darkens it, logo included, then it springs back while the menu opens.
  The keyboard on it, and an `@` search in its place, show in its focus ring. `SessionControlFace` draws the looks as
  copies over the control at rest, faded by layer animations committed before `popUp`: SwiftUI's own changes jump inside the
  menu's event loop.
- The target shows the agent's logo and the session's title, cut in the middle past 132 pt, with
  the title, details and repository in its tooltip (`SessionMenu.row(of:among:)`). With no session picked it shows a grey `@` beside
  "Choose a session", since no agent is chosen (`TargetLabel`). Its width is set, so it springs with the bar. Beside a message field it sits in the box's top row, rising with it out of the bar, parted from the words by a hairline where the grown box curves down, leaving a one-line tab (`targetWidth`, `FollowsFieldTop`, `FieldOutline`). There its focus ring is inset 2.5 pt, short of the hairline, concentric with the box, one line high (`TargetEdges`). A
  pick from its menu is applied a turn later, after the menu's event loop ends, since a change
  made inside it jumped instead of animating. A pick whose image closed or was replaced while
  the menu was open, or in that turn, is dropped and logs `[send] pick dropped` (`Model.targetMenuImage`). Its menu is `SessionMenu.menu`: the
  sessions the person sent to in the last 4 hours, newest send first, then the rest by when the agent last worked; five of them, with
  the target always among them but not first when another session can be: it trades places with the second row, whose group
  then leads (`targetNotFirst`), so Return in the empty search picks the likeliest other session. They are grouped under a header for each repository with Other folders last, then, after a separator, one submenu per project, titled as its header, with its count at its right and every
  running session of that project in it, the top rows too (live ink's Tab steps through the five only).
  The rows that start a session are in neither part unless no session is running (`docs/rules/send.md`). Recent sends rank first because when the agent last worked is a weaker guide: in a replay of 125 of Pete's sends (2026-09-29 to 2026-10-18), that alone ranked the session he chose first for 78, and this order did for 96. The menu's first row is a search field that has the keyboard: typing lists the matches, a session whose title is the query first, then the project of the best-ranked one, the rows that start one after the running ones (a query matches a row's details and the words at its right too; - and _ part words), Return picks the first, and Esc closes the menu (`SessionMenuSearch`). A row starts with its agent's logo, which macOS 27 shows only when the item asks for it (`SessionMenu.item`, `preferredImageVisibility`). A row's title is the name of the Herdr tab its terminal is in, unless Herdr numbered it, else
  the session's name. A session's row is one line: its details, the worktree, the branch and the
  inbox plugin's goal (`SessionMenu.Row.details`; `InboxSummaries` reads the summaries the plugin keeps
  for other tools, only in the format it knows, and `LinkReport` says in counts what it read), are in its tooltip, under its title. At its right the row says
  working, after a green dot, while a turn runs, else when the session was last active
  (`SessionMenu.Activity`). Those words, and a project's count, follow the title after a right tab
  stop in its attributed title, with no `NSMenuItemBadge`, which has no API for its look or its
  distance from the chevron. `SessionMenuIndicators` sets one tab stop for each menu and
  submenu, past the widest row's text, its words and `SessionMenu.indicatorGap`, so the words end
  in one column; the search sets it again after each letter. A menu that holds a view, such as
  the search row, leaves the checkmark's column out of its width, so `SessionMenuIndicators` gives
  it a `minimumWidth` of the width AppKit measures for its other items alone; without it, a checked
  row's words wrap under its title on macOS 15. macOS 27 starts the title of an item
  with no image at the menu's left but measures it from where the others' titles start, so a
  project's row carries a clear 16 pt image (`SessionMenu.showSpace`) to end its count with the
  rows' words, 10 pt before the chevron. A menu with a submenu keeps the chevron's column on every
  row, so there the rows' words end that far short of the menu's right edge. The dot's centre sits on the middle of
  the word's x-height (`IndicatorItem.dotAttachment`). As the menu's delegate it redraws the
  highlighted row's words in `selectedMenuItemTextColor`, since they carry colours of their own. While a row says working, a soft band crosses the word letter by letter, one opacity per
  letter, on live ink's thinking clock (`SessionMenu.shimmer`, one beat across and one at rest), and the dot's soft glow is brightest as each
  pass starts and faintest as it ends, from
  a display link (`ScreenLink`) in the common run loop modes, which include the menu's tracking; the word and the dot are still under
  Reduce Motion or `ui.motion` 0, and the link stops when the menu closes or no row says working. The time is
  in the secondary label grey, as the count and working are. Headers are section headers, as
  written, in AppKit's own section-header font, 11 pt semibold (`SessionMenu.header`). AppKit
  draws a section header's title in the tertiary grey, which replaces any system label colour or
  grey set on it, so the header's secondary grey is a colour of the app's own
  (`SessionMenu.own`). A row cuts its title to `SessionMenu.titleWidth`, since a menu with little
  room on screen wrapped a longer one and drew its first line (`SessionMenu.item`, `fitted`); the
  tooltip keeps it whole. Live ink's row for an agent on the screen that cannot answer says why on
  a second line, its subtitle. AppKit measures a subtitle wider than both its title and
  about 282 pt as two lines, yet draws one, leaving a blank line and the logo below the text, so
  `SessionMenu.setSubtitle` cuts it to fit and the tooltip keeps it whole. `SessionMenuBacking` puts the window colour behind the rows of the menu and each submenu; `QuietSearchField` has no bezel. A Claude Code session is active while the plugin's monitor runs in it,
  and a Codex thread when it was used in the last day, since nothing says which threads the Codex
  app has open. An Antigravity conversation is active while its `runState` is running or
  cancelling, or when it was used in the last day, and its row says working while it runs. Its row
  shows Antigravity's colour arch, `Resources/agents/antigravity.png`, and its tooltip names its
  project.
  The target's menu is an `NSMenu` (`showTargetMenu`), since SwiftUI's `Menu`
  cannot be opened from a key. A press on the target opens it at once, as on a macOS pop-up button:
  the bar's panel opens it before SwiftUI's button, which acts on the release, sees the press (`ToolbarPanel.onPressMenu`,
  `AnnotatorToolbar.pressTarget`), and AppKit's menu tracking then has the press. Dragging onto a
  row and releasing picks it, and a release with no drag leaves the menu open for a second click.
  The press reaches
  the target where its button would take it, the box and its slop, and not while a send is under
  way or the bar is leaving (`Model.shown`). The button's own action is left to VoiceOver. While the
  menu is open, however it opened, the target keeps the contrast it has under the pointer.
  Space opens it a turn later: opened inside the editor's keyDown it took no keys, and a press on its item closed the editor as a press outside.
  That turn is a run loop block, not one of the main queue (`NSMenu.openATurnLater`, for every menu opened from the keyboard): `popUp` returns when the menu closes, and a main queue block
  that has not returned holds up the rest of that queue, which gives the search field the keys and the menu its backing. In the message field,
  Up on the first line or Down on the last opens it the same way, as on a pop-up button, and the
  arrows then move through it (`ToolbarPanel.onMenuKey`). Opened from the keyboard, it opens with
  its first row highlighted, the row Return picks: once the search field has the keys, that row is highlighted as a match is
  (`SessionMenuSearch.install(highlightingFirstRow:)`). No Down key is sent for it, since a Down takes the keyboard from the field and the letters typed next would be lost. A press
  highlights nothing, as on a pop-up button.
- Typing in the menu's search highlights the best match after every letter, by the `@` list's rules
  (`SessionMenu.Matches`, which both use), and Return picks the highlighted row. With no match, or with the words deleted, the highlight goes back to the search's own row, where it is when the menu opens: with none
  highlighted, Right after an arrow moves the caret in the field and opens no submenu. Only the target's menu does this (`highlightsMatch`). In live ink's
  note each letter puts the highlight back on the search's own row, and Return picks the first match. In both, Return picks the row the pointer has highlighted since.
  - While an input method composes a word, the search's own row is highlighted, so Return ends the word. With a match
    highlighted, macOS 27.2.1 performs that row before the field gets the key.
  - The highlight is two undocumented calls of AppKit's own, since no public call highlights an item
    (`NSMenu.highlight(_:)`): `unhighlightItemIfNeededWithoutResigningFirstResponder` on the menu's
    implementation object, then `highlightItem:` on the menu. The second alone
    takes the keyboard from the search field when the search row was highlighted, as it is when the menu opens. Run in
    macOS 15.7.7, it lost most letters, and the two together lost none. The guard checks that both exist. On a macOS without them nothing is highlighted after a
    letter, and Return still picks the best match.
  - No row changes its place while the menu is open (`SessionMenuRows`): after a letter each row shows the session that is
    there now, and rows are added and taken out only at the end. macOS 15's menu is a table that draws a changed title
    by its row's place. A title drawn again, as the highlight or the column of words at the right does, while rows above
    it came or went landed on another session's row (measured on macOS 15.7.7). A header, a project or a row without
    words at its right in the place of another kind of row takes out every row from there and adds new ones.
    Taking every row out at each letter draws the names right too, but the highlight blinks.
  - The tick's column stays while the menu is open. A menu has that column while some item has a tick, so the search
    row has one, which a row that is a view does not draw, whenever a listed session does. On macOS 15.7.7 a tick that moved
    to a new last row left the logos of the rows above on their titles.
  - The highlight goes to the search's own row before a highlighted row is taken out. On macOS 15.7.7 a project's row taken
    out with its submenu open could leave nothing highlighted, though Return still picked the best match.
  - A row chosen with Up or Down after a letter keeps the highlight while the words start with its title, as in the
    `@` list, and it is what Return picks after the pointer clears the highlight. Up stops at the first match. The menu
    moves its highlight with the same key, before the field gets it or after, so the row is read once the key is handled
    (`SessionMenuSearch.noteArrowsChoice`). With words typed the field ignores Up and Down, since it would move its caret
    to the start of the words, where the next letter would land.

The `@` in a message that finds a session by name is in `session-search.md`.
