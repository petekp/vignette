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
  marks' own fractions (`DecisionCard.areas(of:)`). A mark that was not drawn has no area, and its
  option is numbered on nothing.
- Dismiss is a second attribute, `Agent.record(dismissed:on:)`, removed with the question.
- A card that asks leaves the answer's `say` off the picture (`LiveAnswer.cardMarks`), since the rail
  shows it.

## Pushing a question

- `push add --decision` runs the app's binary as `<binary> push` (`PushCommand`), as `reply` does
  (ADR 0013). The script runs it only when the app's Info.plist declares `VignettePushCommand`
  (project.yml): an older binary would start the app instead. The binary checks the decision
  against the URL's marks, writes it to `pushes/<id>/decision.json` in the app's data folder, opens
  the script's `add` URL with `&decision=<id>` added and `-a` naming its own app, and waits
  `ReplyCommand.receiptTimeout` for `receipt.json` there. It removes the folder once it has the
  receipt. Both paths come from the id, which must be a lowercase UUID, so a URL names no path.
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
