# Decisions

A decision is a question an agent asks about its card, with the options the person picks from
(ADR 0039). `docs/glossary.md` defines the words.

## The shape

- One shape, `Decision` (`Decision.swift`), reaches Vignette three ways: inside a live ink answer's
  JSON, with `reply --marks --decision`, and with `push add --decision` (ADR 0040). `Decision.parse`
  reads it in the helper and again in the app, so both refuse and cut the same things. Structure is
  refused with a message that says what to fix; a prompt, title or detail over its limit is cut at
  a word with `AgentTitle.clipped` and named under `cut`, as `<id>.title`.
- The protocol accepts `"kind": "multi"` and linked `questions`. The skill and the usage text name
  them only once the rail shows them.

## Where a card keeps its question

- The card's question is an agent attribute on its image file, written by
  `Agent.record(decision:on:)` as a `DecisionCard`: the decision, the session's words, the person's
  note it answers, where each linked mark was drawn (`areas`, fractions of the picture by mark
  index) and when it was asked. The drawing file does not change (ADR 0040). A push onto the file,
  `Agent.record(agent:origin:on:)`, removes it, since a new push asks its own question or none.
  Reading it back goes through `Decision.parse` again, so a hand-edited attribute cannot hold what
  the helper would refuse.
- The areas are measured where the marks are drawn: `ResultCard.marks` gives live ink's targets,
  an answer drawn on the sent picture uses each mark's `box`, and a push or a reply uses the agent
  marks' own fractions (`DecisionCard.areas(of:)`). A mark that was not drawn has no area. What an
  option lights is its own `area` with its marks' areas (`DecisionCard.lit`), and an option with
  neither lights nothing.
- A card that asks shows neither the answer's `say` nor the person's own note, on the picture (`LiveAnswer.cardMarks`) or in the
  rail: both are noise beside a choice. What choosing needs is in the question and the options' details.

## The rail

- A card with a question opens with the decision rail beside its picture (`DecisionRailPanel`,
  `DecisionRailView`), on the toolbar's second panel, `AnnotatorToolbar.railPanel`. While
  `AnnotatorToolbar.Model.decides` is true, the message field moves from the bar to the rail, and
  `AnnotatorToolbar.fieldPanel` names the panel that holds it. So typing on open, Esc, the Command
  keys and undo work in the rail's field as they do on the bar's.
- Once a send that picked reached its client, the rail opens folded to that answer: the options picked,
  how long ago, and the person's own words with it (`Record.typed`), none of Vignette's. The newest such send is the answer.
  It is read from the card's sends each time, never stored apart (`ScreenshotRequests.picks(of:)`).
- "Change answer" brings the options back with the earlier pick marked, and "Keep my answer" folds them again.
  A question that takes several starts from the picks sent. Only a pick that differs from the answer goes with a
  send (`DecisionRail.picked`), so a follow-up in words or a drawing names no answer.
- With an answer, Send is grey until there is something new: words, another pick, or a drawing the card's newest
  send did not carry (`AppDelegate.isNew`). Return then pulses the card. Folded, digits and arrows are the field's.
- "*Agent* is working on it" shows only while Vignette sees the answer's turn run (`DecisionTurns`), for a client that
  reports turns. It is kept in memory, so after a relaunch the line is absent. A picture sent back on any send since the
  answer takes its place, and Show opens it.
- The options fold as one list: the rows that go keep their places above and below the answer, outside what
  shows, and the rail's height follows on the same spring. `DecisionRailPlaces` says where every part is at any point of the fold.
- Words never show cut through while the list opens: they stay clear until the edge that uncovers them is past them, and
  fade in as it moves on (`DecisionRailPlaces.Row.words`). "Change answer" and "Keep my answer" cross over with the fold (`ChangeLink`).
- With Reduce Motion the list fades to faint, changes in one frame at its new height, and fades back in
  (`DecisionRailModel.drawn`), so no frame shows both lists or a gap. Send's title does the same inside its button.
- While an answer is changed, the other options' titles, fills and edges step back, and their descriptions keep the panel's quiet
  grey, which has at least 4.5:1. The new pick's number stays grey: its card's fill and edge say it is picked.
- No step of a move waits for the app. Each part of the rail is a small SwiftUI view that stays laid out at its whole height
  (`RailPartHost`), in plain layer-backed views that clip it. A move puts those views where they come to rest and gives their
  layers the way there as Core Animation keyframes, all read from `DecisionRailPlaces` (`DecisionRailView.place`).
  `DecisionRailMotion` adds a spring for each change to the ones still running, so a fold turned back halfway keeps its place and speed.
- The press that starts a fold changes nothing in SwiftUI before the fold is on its way. Send, the line under the answer and each option's
  card change after it, one a turn (`showInTurns`), since after a pause SwiftUI's first update alone can take longer than a refresh.
- While the rail moves, AppKit finds views where they come to rest. `DecisionRailPanel.onWhatIsDrawn` moves a press to the part
  that is drawn under it. A press on the message's words goes no further: it puts the caret at the end, since AppKit would select from
  where the words come to rest to where they are drawn.
- `DecisionRailView.point(at:)` reads the pointer against what is drawn too, with the question's real scroll offset. Under a pointer that
  stays, `lookAgain` lights the option that comes to rest there as soon as it is drawn there for good, and none that only passes by. It
  asks where the pointer is at that moment (`DecisionRailPanel.pointer`), since the panel does not hear it leave over the clear space
  beside the rail. A pointer off the panel lights nothing.
- Each move of the rail writes one `[frames] decision-rail` line (`DecisionRailFrames`). It has the longest turn
  of the main thread while the rail moves (`longest-ms`) and, when a press asked for the move, `press-to-move-ms`: the time until the
  window server has the move, which shows it at the next refresh. It listens to the run loop, since a display link on the main
  thread holds up the work after a press.
- An answered question's other options get their words after the rail's first frame, one a turn (`addWordsInTurns`), so it opens
  no later for them. The view of the card before it is taken down after that frame too.
- The glass is as tall as the rail gets during the move, and no taller (`DecisionRailView.place`). The window server blurs all of it, also
  what the rail's edge cuts off, and glass as tall as the panel made the screen miss a frame as a fold started.
- The question's scroll bar is drawn over the cards, whatever the Mac's setting (`RailQuestionScroll`), or it would cut off their right edge.
- Send's title moves by `SendTitleMotion`: "Send" stays one piece in its place, the rest comes in
  and goes out at the button's edge, and the width springs from where it is. "Change to" shares no word
  with "Send", so it waits for "Send" to fade, and then stays in place from one new pick to the next.
- The whole way of a title is worked out when it changes (`SendTitleRun`), and the window server plays it (`SendButtonView`). A title
  that changes again on the way starts from where the last one is, at its speed. The button's edge masks the words, so no letter shows outside it.
  Send is disabled with SwiftUI's `disabled`, since SwiftUI sets `isEnabled` on a control it hosts.
- "Change answer" and "Keep my answer" fade in the window server too (`FadingWords`). The words of a card that folds away
  change once the fold is over (`DecisionRailView.show`), as SwiftUI would draw a fade in them on the main thread at each refresh.
- The rules for staging, Send's words and Return live in `DecisionRail`, which has no AppKit and is
  tested in `DecisionRailTests`. The rail shows the decision's first question. Nothing is staged
  when it opens, the recommended option included.
- Return sends only to the session the card came from (`ToolbarOffer.reply`). On a card that names
  none, Return shows "⌘Return sends to the session you pick" under the message box, and ⌘Return sends. With
  nothing staged, typed or drawn, Return pulses the options and sends nothing. An option that can't
  be undone goes only by a click (ADR 0041): Return and ⌘Return show "Click <title> to send it".
  `AnnotationController.allowsSend` applies these to every send from the card, the bar's and a
  comment popover's ⌘Return included.
- An option that can't be undone and was already sent is locked (`DecisionRail.isLocked`), also after "Change answer". It reads as
  unavailable without fading: its title is in the grey of the details, and its card has no fill, no hover
  fill and no number, since its key does nothing.
- The panel's small words share one grey, `DecisionRailView.quiet`. In light it is darker than the
  system's secondary grey, which is under 4.5:1 on white. The message box's placeholder is `MessageTextField`'s.
- An option that can't be undone has its title, number and check in a red that reads at 4.5:1 or better on its own picked fill
  (`DecisionRailView.destructiveWords`): darker than the system's in light, lighter in dark, as `accentWords` does the blue. The hint
  under the message box has the same red. The title steps back less than the others' while an answer is changed, to stay over 4.5:1. Its edge
  and fill, and Send, keep the system's red.
- The rail has no close button. Esc and a click outside close the card and leave its question open.
- A card whose question is open wears "Asks" on its tab until a send from it reaches a session
  (`Card.asks`, `DecisionCard.asks(at:)`). `ThumbnailController.refreshAsks` reads it again after each send.
- A card with a question fits and zooms within the visible frame less the rail's width and its gap
  (`ThumbnailController.annotatorRoom(for:)`). The stack slides off the screen's edge while such a
  card is open, keeping the open card's empty slot, and slides back when the editor lets go
  (`ThumbnailController.makeRoom(for:)`). The rail follows the frame at every zoom tick
  (`AnnotationController.moveFrame`), its top at the picture's.
- With no session to send to, the message box offers "Choose a session" at the left of Send, which
  opens the bar's session menu, or says "No session to send to" when there is none to choose.
- The message box holds its words over a row of their own for Send, so no word runs under it. The rail
  grows with the message, down to the screen's margin and then up, until it fills the room between the
  margins. Then the box shows as many whole lines as fit and the words scroll in it, and the options and
  Send stay in view. Options taller than the room scroll over a box of one line. `DecisionRailFit`
  holds this arithmetic. AppKit does not scroll the box to the caret, since the field in it is as tall
  as its words: `followCaret` does. The box's scroll bar is drawn over the words, whatever the Mac's
  setting, so the field keeps its width when the box fills (`ScrollBarOverWords`).
- The rail's panel is as tall as that room at all times, and the rail grows inside it on a spring, so
  no window is resized while it moves. A press, a scroll and a move of the pointer over the clear rest of
  the panel are for what is under it. The panel ignores the mouse while the pointer is there
  (`DecisionRailPanel.passMouseBesideRail`), since macOS 15 can give a window what falls on its clear pixels.
  `DecisionRailPanel.shownFrame` is where the rail is, not the panel's frame.

## The light on the picture

- While an option is pointed at in the rail, or staged by a digit or an arrow, the rest of the
  picture dims and the option's part stays lit, with a thin edge in the accent colour, red for an
  option that can't be undone (`DecisionLight`, `DecisionLightLayer`). Nothing else draws an area
  on the picture. The picture takes no clicks for options.

## Pushing a question

- `push add --decision` runs the app's binary as `<binary> push` (`PushCommand`), as `reply` does
  (ADR 0013). The script runs it only when the app's Info.plist declares `VignettePushCommand`
  (project.yml): an older binary would start the app instead. The binary checks the decision
  against the URL's marks, writes it to `pushes/<id>/decision.json` in the app's data folder, opens
  the script's `add` URL with `&decision=<id>` added and `-a` naming its own app, and waits
  `ReplyCommand.receiptTimeout` for `receipt.json` there. Both paths come from the id, which must be a lowercase UUID, so a URL names no path.
- `FolderWrites.add` reads the decision before it copies anything. A refusal at any step of `add`
  writes a refused receipt with the same words as its `[add] error` line, and one before the copy
  leaves no file. The question is recorded on the file right after its agent, and the receipt says
  accepted once the push's marks are in its drawing, or at once with none. When the marks fail to join, the question is removed, since its
  numbers would point at nothing.
