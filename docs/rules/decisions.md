# Decisions

A decision is a question an agent asks about its card, with the options the person picks from
(ADR 0039). `docs/glossary.md` defines the words.

## The shape

- One shape, `Decision` (`Decision.swift`), reaches Vignette three ways: inside a live ink answer's
  JSON, with `reply --marks --decision`, and with `push add --decision` (ADR 0040). `Decision.parse`
  reads it in the helper and again in the app, so both refuse and cut the same things. Structure is
  refused with a message that says what to fix; a prompt, title or detail over its limit is cut at
  a word with `AgentTitle.clipped` and named under `cut`, as `<id>.title`.
- Reply protocol 9 carries it: `ReplyProtocol.Bundle.decision` for a reply drawn with marks, and
  `LiveAnswer.decision` inside an answer. An answer carries a decision or `actions`, never both.
  With two or more `actions` and no decision, `LiveAnswer.asking(id:)` reads the actions as one, the
  answer's `say` as its question.
- An option's `marks` are indexes into the marks that came with the decision. They must be below
  that count, so the helper refuses an index the card could not number. An answer with a decision
  may carry `Decision.maxAnswerMarks` marks; one without keeps `LiveAnswer.maxMarks`.
- An option's `area` is the part of the picture it is about: `{"x", "y", "w", "h"}`, fractions
  of the picture from its top left, each 0 to 1 (ADR 0042). It is cut at the picture's edge, and
  one with no width or height is refused. It is never a mark: it is not drawn on the picture, not
  part of the drawing, and not sent back. Cards stored before areas have none and open as before.
- The protocol accepts `"kind": "multi"` and linked `questions`. The skill and the usage text name
  them only once the rail shows them.

## Where a card keeps its question

- The card's question is an agent attribute on its image file, written by
  `Agent.record(decision:on:)` as a `DecisionCard`: the decision, the session's words, the person's
  note it answers, where each linked mark was drawn (`areas`, fractions of the picture by mark
  index) and when it was asked. The drawing file does not change (ADR 0028). A push onto the file,
  `Agent.record(agent:origin:on:)`, removes it, since a new push asks its own question or none.
  Reading it back goes through `Decision.parse` again, so a hand-edited attribute cannot hold what
  the helper would refuse.
- The areas are measured where the marks are drawn: `ResultCard.marks` gives live ink's targets,
  an answer drawn on the sent picture uses each mark's `box`, and a push or a reply uses the agent
  marks' own fractions (`DecisionCard.areas(of:)`). A mark that was not drawn has no area. What an
  option lights is its own `area` with its marks' areas (`DecisionCard.lit`), and an option with
  neither lights nothing.
- Dismiss is a second attribute, `Agent.record(dismissed:on:)`, removed with the question.
- A card that asks leaves the answer's `say` off the picture (`LiveAnswer.cardMarks`), since the rail
  shows it.

## The rail

- A card with a question opens with the decision rail beside its picture (`DecisionRailPanel`,
  `DecisionRailView`), on the toolbar's second panel, `AnnotatorToolbar.railPanel`. While
  `AnnotatorToolbar.Model.decides` is true, the message field moves from the bar to the rail, and
  `AnnotatorToolbar.fieldPanel` names the panel that holds it. So typing on open, Esc, the Command
  keys and undo work in the rail's field as they do on the bar's.
- The rules for staging, Send's words and Return live in `DecisionRail`, which has no AppKit and is
  tested in `DecisionRailTests`. The rail shows the decision's first question. Nothing is staged
  when it opens, the recommended option included.
- A digit stages its option, on the picture or in an untouched field. Up and Down move the staged
  option on a question that picks one, except on the picture while a mark is selected, which they
  nudge. A digit typed on a box or arrow just drawn starts its note.
- Return sends only to the session the card came from (`ToolbarOffer.reply`). On a card that names
  none, Return shows "⌘Return sends to the session you pick" under Send, and ⌘Return sends. With
  nothing staged, typed or drawn, Return pulses the options and sends nothing. An option that can't
  be undone goes only by a click (ADR 0041): Return and ⌘Return show "Click <title> to send it".
  `AnnotationController.allowsSend` applies these to every send from the card, the bar's and a
  comment popover's ⌘Return included.
- The rail counts the person's own marks and comments in its chip, "2 marks · 3 comments", from
  the drawing as it changes. They go in Send's line with the pick.
- Dismiss records the dismissal and sends the run `questionDismissed`, which closes the card unsent
  as Send does, and a queue goes on. The card keeps its question: it opens with the rail again.
- A card whose question is open wears "Asks" on its tab (`Card.asks`, `DecisionCard.asks(at:)`):
  no Dismiss, and no send since it was asked. `ThumbnailController.refreshAsks` reads it again
  after Dismiss and after each send.
- A card with a question fits and zooms within the visible frame less the rail's width and its gap
  (`ThumbnailController.annotatorRoom(for:)`). The stack slides off the screen's edge while such a
  card is open, keeping the open card's empty slot, and slides back when the editor lets go
  (`ThumbnailController.makeRoom(for:)`). The rail follows the frame at every zoom tick
  (`AnnotationController.moveFrame`), its top at the picture's. It is as tall as what it holds
  (`DecisionRailModel.naturalHeight`), past the picture's foot when it holds more, and rises when the
  screen's foot would cut it. Only a screen shorter than it makes it scroll
  (`DecisionRailPanel.railFrame`).
- The rail has no header. Each option's card holds its label, its title, the quiet grey words
  "Recommended" and "sent earlier", and its detail. The quiet words follow the title on its line,
  joined to its last word by no-break spaces, so they wrap with that word and never alone. When every title starts with a label such as
  `A.` or `1)`, the badge shows the agent's label and a faint digit names its key; otherwise the
  badges number the options (`DecisionRail.labels`). The ✕ in the corner dismisses, as Esc does.
  The foot says which session Send goes to, or offers "Choose a session", which opens the bar's
  session menu. The field says "Add words, or just pick". The rail draws that placeholder itself, in
  `NSColor.placeholderTextColor`: a plain SwiftUI text field on macOS draws its own nearly as dark as
  typed text, and ignores a styled prompt.
- A comment's popover and hover card keep left of the rail, less `ui.annotationToolbarGap`
  (`ThumbnailController.roomBesideStack`, `docs/rules/pin-popover-place.md`).
- Earlier picks come from the send records whose lines reached their client
  (`ScreenshotRequests.picks(of:)`). `DecisionRail` counts only those sent since the card's question was
  asked, since a file can be asked a second one. The rail marks each option an earlier send picked "sent earlier", and
  Send then says "Send again". An option that can't be undone and was already sent is locked.

## The light on the picture

- While an option is pointed at in the rail, or staged by a digit or an arrow, the rest of the
  picture dims and the option's part stays lit, with a thin edge in the accent colour, red for an
  option that can't be undone (`DecisionLight`, `DecisionLightLayer`). Nothing else draws an area
  on the picture. The picture takes no clicks for options.
- The light is a layer on the editor's picture layer, in image pixels, so it follows every zoom
  step. It is never part of the drawing, and `AnnotationController.hideWindows` and opening
  another card take it off at once.
- From one option to the next the dimming holds its strength, and only the opening moves, on
  springs a new target redirects from where they are at the speed they have. Each option's card
  owns half the gap to the next, so the pointer is always on one of them. The dimming clears only
  once the pointer has left the list for the tweak `decisionLightGrace`, 0.1 s; coming back within it changes
  nothing. An option with no part lets the dimming ease out, and the next option with one brings it
  back. Below `DecisionLight.unseen` the opening goes straight to its next part, since nobody sees it move.
- A key's light stays when the pointer is off the list. Moving the pointer, a press on the picture,
  a key the rail does not take, or typing in the field takes it off.
- The springs step on live ink's clock (`InkClock.onTick`), with the time the frame shows, and stop
  once they rest. With Reduce Motion the opening moves at once and only the dimming fades
  (`Settings.fadeScale`). `DecisionLightTests` walks scripted pointer paths at 120 frames a second.
- The dimming's strength, 0.55, and the move, the fade and the grace are tweaks in the Annotator
  section's Decision light group (`decisionDim`, `decisionLightMove`, `decisionLightFade`,
  `decisionLightGrace`), read each time an option is lit. The move scales with motion; the fade with
  `fadeScale`.

## Pushing a question

- `push add --decision` runs the app's binary as `<binary> push` (`PushCommand`), as `reply` does
  (ADR 0013). The script runs it only when the app's Info.plist declares `VignettePushCommand`
  (project.yml): an older binary would start the app instead. The binary checks the decision
  against the URL's marks, writes it to `pushes/<id>/decision.json` in the app's data folder, opens
  the script's `add` URL with `&decision=<id>` added and `-a` naming its own app, and waits
  `ReplyCommand.receiptTimeout` for `receipt.json` there. It removes the folder once it has the
  receipt. When it stopped waiting first, the folder stays, and the app removes any over an hour old as it
  answers a later push (`PushCommand.answer`). Both paths come from the id, which must be a lowercase UUID, so a URL names no path.
- `FolderWrites.add` reads the decision before it copies anything. A refusal at any step of `add`
  writes a refused receipt with the same words as its `[add] error` line, and the image is not
  copied. The question is recorded on the file right after its agent, and the receipt says accepted
  once the card is presented. When the marks fail to join, the question is removed, since its
  numbers would point at nothing.

## What Send carries

- A pick goes in the send's line (`ScreenshotRequests.requestLine`). The person's answer leads their
  words, `Picked "Pill with an arrow" for "<prompt>".`, before their message and their pins' words.
  The ids follow the picture in Vignette's note, `Decision "flip-style": picked "pill".`, and a new
  answer from the same card says what it replaces and how long ago that went. One line, so the
  monitor makes it one message.
- The send's record keeps the pick (`Record.picked`). The card reads what was sent from its records,
  so a send taken back with Don't send leaves no pick and no lock (ADR 0041).
- The person's own new pins on a deciding card are draft pins, which wait for Send (ADR 0038), so
  they travel in the same line as the pick. Replies on the agent's pins and `@`-tagged comments keep
  their live rule.
