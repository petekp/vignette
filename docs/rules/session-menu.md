# The target and its menu

This file covers the toolbar's target and the session menu it opens. The bar is in `annotator-toolbar.md`.

- The target shows the agent's logo and the session's title, cut in the middle past 132 pt, with
  the title, details and repository in its tooltip (`SessionMenu.row(of:among:)`). Its width is set, so it springs with the bar. Beside a message field it sits in the box's top row, rising with it out of the bar, parted from the words by a hairline where the grown box curves down, leaving a one-line tab (`targetWidth`, `FollowsFieldTop`, `FieldOutline`). There its hover shade, open-menu shade and focus ring are one rounded rectangle inset 2.5 pt, short of the hairline, concentric with the box, one line high (`TargetShade`). A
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
  a timer in the common run loop modes, which include the menu's tracking; the word and the dot are still under
  Reduce Motion or `ui.motion` 0, and the timer stops when the menu closes or no row says working. The time is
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
  menu is open, however it opened, the target darkens as a pop-up button does and hides its hairline (`TargetShade`).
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
- `FieldAtSearch` runs the `@` search of one text field: the list, what it finds, its keys, and the pick. It knows the
  field only as an `AtSearchHost`. The annotator's message field has one (`AnnotatorToolbar+AtSearch.swift`), and so has live ink's
  comment field, whose own rules are in `docs/live-ink-note.md`. The rules below are the message field's, and the comment's
  where that file says nothing else.
- An `@` typed in the message field lists the sessions under the target, where a word would start:
  in an empty field, or after a space or a line break (`AtSearch`, `ToolbarPanel.onAt`; Pete,
  2026-12-22). It goes by the character typed, since layouts have it on different keys. Elsewhere in
  a word, pasted, dictated, or while an input method composes, it is a plain character. So it is
  where the bar has no target to pick: Copy alone, Reply, or while a send is under way. The rail's
  message field on a card that asks lists nothing.
- An `@` typed on the image does the same from there: the message field takes the keys, the `@` goes
  after its words, and the sessions are listed (`AnnotatorToolbar.keyOnImage`; Pete, 2026-12-23). The
  field comes with the session list, over half a second after the image opens, so the `@` and the keys after it
  wait for it up to 3 s (`KeysForMessage`): on the image the letters would pick tools. Esc, a press, a
  Command key or leaving the app drops them, and Cmd+Return sends once they are typed, never before,
  and not at all after an `@` alone, whose session had not been shown yet. With no session chosen
  there is no field, so the target's menu opens and its search takes the letters. Right after a box or an arrow is drawn
  the `@` lists the sessions too (Pete, 2026-12-23: "List sessions"), unless a letter typed before it is held as
  the start of a note (`EditorCore.holdsKey`). On a card that replies or asks it lists nothing.
- That list is Vignette's own window (`SessionList`), not the target's `NSMenu`, because a menu takes
  the keyboard. The field keeps the keyboard and
  the words stay in the message. The best match is highlighted after every letter, and it is the row
  Return picks. After an `@` alone no row is highlighted until a letter or an arrow (Pete, 2026-12-23). Of
  sessions with one title, the bar's own is highlighted. The list draws the menu's own items (`SessionMenu.item`) at the places AppKit gives
  them, without the search field or the projects' submenus. With only an `@` it lists the menu's top rows.
  The menu it searches is built when the `@` is typed and kept from key to key. It is built again only when the
  sessions, the target or the agents on the screen change (`MenuAtSearch`), and it keeps its rows' words folded for search
  (`SessionMenu.FoldedWords`), because every letter typed compares them all.
- While the list is open (`FieldAtSearch.keyDown`):
  - Return, with Shift or without, Tab, or a click on a row picks the highlighted session, takes the `@` and its words
    out, and leaves the caret where the `@` was. It sends nothing: the next Return does (`returnInMessage`; Pete,
    2026-12-24: "it should assume the user meant to select the currently focused menu item").
  - Cmd+Return and Send pick it the same way and send to it at once (`sendFromMessage`).
  - With words that match nothing they all beep, and nothing is picked or sent.
  - After an `@` alone, Return and Tab keep the bar's session, as a pick of it, and send nothing
    (`keepTarget`). Cmd+Return and Send send to it.
  - Up and Down move the highlight until the next letter, or for as long as the words start with the
    title of the row they chose. The pointer only lightens a row, so Return never follows it.
  - An `@` alone never stays in the message, however its list closes (Pete, 2026-12-23: "we should
    also be removing the orphaned @ symbol left behind in the input"). Only `@` and a space is plain
    words.
  - Esc puts the message back as it was before the `@`, and Undo brings back letters typed after it.
    Return and Esc then do what they did before the `@`, so Esc and Return never send to a
    session Vignette picked. Letters and arrows are the message's from the `@` on (`Model.typedAt`).
  - When the caret leaves the words, or a press on the picture takes the keys, a session's whole title
    picks that session, and other letters stay (`settle`). When another app takes the keys or the card
    closes, the title stays too: a card with nothing sent keeps no pick, so it would reopen on another
    session with the name gone.
  - A space typed when no session matches, or a line break, closes the list and keeps the words
    (`AtSearch.ends`). "@2x icons" can be typed straight through.
  - Repeats of the Return, Tab or Esc that closed the list do nothing (`repeatsKeyThatClosedList`): a
    key held a moment too long would send, or close the annotator.
  - An edit that makes the words match a session again opens the list again, as when "@inbxo " is
    corrected (`FieldAtSearch.closed`). After Esc, a pick or the panel losing the keys it stays closed,
    and its words name nobody.
  - A session's whole title, a space and the message's first letter pick that session without Tab
    (`AtSearch.namedSession`; Pete, 2026-12-23). The bar shows it, the `@`, the title and the space
    leave the message, and every other letter and the caret stay. "@inbox please fix this" goes to
    Inbox. So does a line break after the title.
    - Only a whole title straight after the `@` names a session, and the longest one that fits, so "@media query" stays plain
      words. The pick waits while the words may still become a longer title: "@inbox mo" with a
      session called "Inbox mods". A match in a row's details or header does not hold it back, or
      "@inbox fix" and Return could go to a session whose details mention both words.
    - The suffix that tells equal titles apart need not be typed. Of the sessions with one title, the
      pick is the one an arrow chose, else the highlighted one, else the one Return picks for the title alone.
    - A row that starts a session is never named, since only a person's pick starts one.
    - The pick waits a turn, or for the next key, because the text view may be part way through an
      insertion. It waits for a composed word to end, and for the caret to leave the
      title, which may still be under correction. With the list closed, Return makes a waiting pick before it sends
      (`pickNamedSession`).
    - Words typed before their session is listed pick it once it is, while the caret is still in them.
      A session picked another way in between stays (`choose` ends the search).
    - Undo after the pick brings the `@` and the title back as plain words. The target stays.
  - When the sessions change, the highlight stays on its session, since Return may be on its way. Only
    a session whose title is the words takes it, and not from a row an arrow chose. When the
    highlighted session closes, none is highlighted until the next letter or arrow
    (`SessionMenu.Matches.sessionsChanged`).
  - The words at a row's right do not count, so "@5" does not find "5 min ago".
  - The field's spelling correction (`Model.searching`), text replacement and inline prediction
    (`TypingAsTyped`) are off.
  - The field also submits on its own, as when an input method passes on the Return that ended a word.
    It has let go of its text view by then, so the words are read from `Model.message`, and the search
    outlasts the caret leaving its words by one turn (`closeIfTheCaretLeft`).
- The words are read from the text view again before a key acts, so a key typed fast acts on what is
  in the field.
