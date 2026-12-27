# The `@` that searches for a session

An `@` typed in a message picks the session it goes to by name. The target it changes, and the menu that
lists every session, are in `session-menu.md`.

- `FieldAtSearch` runs the `@` search of one text field: the list, what it finds, its keys, and the pick. It knows the
  field only as an `AtSearchHost`. The annotator's message field has one (`AnnotatorToolbar+AtSearch.swift`), and so has live ink's
  comment field, whose own rules are in `docs/live-ink-note.md`. The rules below are the message field's, and the comment's
  where that file says nothing else and they do not name the session control.
- During a search from the message field, the session control is the search (`SearchField`, `ToolbarView.searchFace`; Pete,
  2026-12-26: "should we replace the model with the @ symbol and anything else they type when finding a section").
  - The `@` stands in the logo's place and the letters start where the name starts. Until the first letter the old name
    stands after the caret in grey, since Return keeps that session. The chevron goes and the ground is dark.
  - The letters are typed in a one-line text field of the control's own, which takes the keys in the turn the `@` is typed. So
    selection, Copy, dictation, input methods and VoiceOver work in it as in any field, and Cmd+A selects the letters alone.
  - The message keeps its words as they were, without the `@`, and so does what is stored with the screenshot. A faint line
    holds the `@`'s place among them (`Model.searchMark`).
  - The control keeps the width the old name gave it, so nothing beside it moves. Longer letters scroll, and fade before the `@`.
  - When the search ends, the `@` and its letters go into the message and what the ending takes out is taken out in the same turn
    (`AnnotatorToolbar.returnLetters`). So every ending has the message, the caret and the Undo steps it would have had
    with the letters typed there.
  - The logo and the name go in the frame in which the `@` comes, so a name still leaving is never brought back by a quick
    ending. They come back in the same fade in which the `@` and its letters go (`ToolbarView.searchEnd`).
  - VoiceOver hears "Find a session. tw-fade now." as the field takes the keys, then "Session: inbox" after a pick or
    "Still tw-fade" when the session stays.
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
  the letters stay where they are typed. The best match is highlighted after every letter, and it is the row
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
  - Left before the first letter, Right after the last when words of the message follow, and a press on the message, on the
    control outside the letters or on the picture leave the search. A session's whole title picks that session, and any other letters go, as with Esc
    (`leavePickingNamedOrCancel`; Pete, 2026-12-26).
  - Backspace before the first letter takes the `@`, and letters after it become the message's words.
  - Undo takes the search back and leaves no step. The next Undo is the message's.
  - Up and Down move the highlight until the next letter, or for as long as the words start with the
    title of the row they chose. The pointer only lightens a row, so Return never follows it.
  - An `@` alone never stays in the message, however its list closes (Pete, 2026-12-23: "we should
    also be removing the orphaned @ symbol left behind in the input"). Only `@` and a space is plain
    words.
  - Esc puts the message back as it was before the `@`, and Undo brings back letters typed after it.
    Return and Esc then do what they did before the `@`, so Esc and Return never send to a
    session Vignette picked. Letters and arrows are the message's from the `@` on (`Model.typedAt`).
  - When another app takes the keys or the card closes, the `@` and its letters go into the message, a whole title too: a
    card with nothing sent keeps no pick, so it would reopen on another session with the name gone.
  - In a live comment, when the caret leaves the words, a session's whole title picks that session, and other letters
    stay (`settle`).
  - A space typed when no session matches, or a line break, closes the list and puts the words in the message
    (`AtSearch.ends`). "@2x icons" can be typed straight through. Until then letters that match nothing stay in the
    control, where Backspace corrects them.
  - Repeats of the Return, Tab or Esc that closed the list do nothing (`repeatsKeyThatClosedList`): a
    key held a moment too long would send, or close the annotator.
  - Letters that went into the message are plain words, however they are edited. A new `@` starts a new search.
  - In a live comment, an edit that makes the words match a session again opens the list again, as when "@inbxo " is
    corrected (`FieldAtSearch.closed`). After Esc, a pick or the comment losing the keys it stays closed,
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
    - In a live comment, words typed before their session is listed pick it once it is, while the caret is still in them.
      A session picked another way in between stays (`choose` ends the search).
    - Undo after the pick brings the `@` and the title back as plain words. The target stays.
  - When the sessions change, the highlight stays on its session, since Return may be on its way. Only
    a session whose title is the words takes it, and not from a row an arrow chose. When the
    highlighted session closes, none is highlighted until the next letter or arrow
    (`SessionMenu.Matches.sessionsChanged`).
  - The words at a row's right do not count, so "@5" does not find "5 min ago".
  - Spelling correction, text replacement and inline prediction (`TypingAsTyped`) are off in the control.
  - An input method may pass on the Return that ended a word. It reaches the control's field as a command, and does what
    Return does (`AnnotatorToolbar.searchCommand`). A live comment's field has let go of its text view by then, so its search
    outlasts the caret leaving its words by one turn (`closeIfTheCaretLeft`).
- The words are read from the text view again before a key acts, so a key typed fast acts on what is
  in the field.
