# One decision shape in reply protocol 9

Status: accepted, 2026-12-20, with ADR 0039. Amended by ADR 0042.

A decision reaches Vignette three ways: a live ink answer (`reply --answer`), a reply drawn on the
person's picture (`reply --marks`), and an image an agent pushes (`push add`). Each needs the same
question, options, limits and checks, so the panel looks and answers the same whichever agent asks.

## What happens

Reply protocol version 9 adds one optional `decision` object. An answer carries it inside its JSON,
`reply --marks` takes it with `--decision <file>`, and `push add --decision <file>` takes it for a
pushed image. One validator, `Decision`, reads it in the helper and again in the app. Structure is
refused with a message that names what to fix. A text that is too long is cut at a word, and the
helper's JSON line names what was cut under `cut`, as a title's is.

An answer's `actions` stay accepted. With no `decision`, the app reads two or more as one: the answer's
words are the question and each action an option. An answer may not carry both.

`push add --decision` goes through the app's own binary, as `reply` does (ADR 0013). `push` alone
only opens a URL and exits 0, so a refusal could never reach the agent. With `--decision`, the
binary writes the decision to `pushes/<id>/decision.json` in the app's data folder, opens the `add`
URL with `decision=<id>`, and waits for the app's `receipt.json` there. The app derives both paths
from the id, so a URL can name neither.

The decision is stored as an attribute on the card's image file, beside the agent's title and
session (`Agent.record`). A later push onto the file replaces it. The drawing file does not change (ADR 0028).

## What was weighed

- A separate shape for each path. Three validators would drift, and the panel would need to read
  three.
- Keeping version 8 and adding the field. A version 8 helper writing a decision an older app drops
  would look sent and never ask. The version moves, and the helper and the app move together.
- Refusing a title two characters too long. An agent that gets exit 1 for that gives up and answers
  in the terminal.
- Storing the decision in the drawing file. Writers that don't know a key drop it, and the drawing
  is the person's to edit.
- Reading the decision file from a path the `add` URL names. The app would then write its receipt
  to a path a URL chose.
