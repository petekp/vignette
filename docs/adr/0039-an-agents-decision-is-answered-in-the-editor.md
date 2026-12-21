# An agent's decision is answered in the editor

Status: accepted, 2026-12-20. Pete chose the rail beside the picture ("A Rail beside"), comparison
by flip first ("Flip first"), and that the stack steps aside while a decision is open ("Yes, step
aside"). It amends ADR 0023: the card stays the answer's home, and the editor is where its decision
is answered. `docs/rules/decisions.md` has the rules.

An agent often ends a turn with a question that has a few answers: which of three styles stays,
whether to delete 14 accounts or 12. Live ink's result card showed the question as a text mark on
the picture, and its `actions` only as buttons on the responder. The person answered in the
terminal, away from the picture the question was about.

## What happens

A card can carry a decision: a question and two to six options. Opening the card shows the picture
on the left and a rail on the right. The rail holds who asks, the person's own note, the session's
words, the question, the options, a message field, Dismiss and Send. The person stages an option
with a click or a digit. Staging sends nothing. They may draw, pin and comment on the picture as on
any card, and type words. Send carries the pick, the words, the drawing and the draft comments in
the one line Send already writes.

The session's words leave the picture when there is a decision: the rail shows them. The editor
draws each option's number beside its marks over the picture, without adding them to the drawing.

Return sends only to the session the card came from, as the toolbar's rule has it. Return with
nothing staged, typed or drawn sends nothing. Dismiss clears the question without a message. A card
with an open decision wears an "Asks" badge.

While a decision is open the stack steps aside, so the picture keeps the room the rail leaves it.
During a walk of several cards, ← and → move within the walk, and the rail's header repeats the last
send's Don't send.

## What was weighed

- Answering on the card in the corner. A card is too small for the question, the options' lines and
  words together, and the evidence is the picture.
- A panel floating over the picture. It keeps more of the picture but covers its right edge, where
  pages put their actions.
- Building the decision from the editor's own parts: the title block, a column of numbers and the
  toolbar's field. It split one decision across three places, and an `add` card's title had nowhere
  to go.
- Sending on the click of an option. People look at an option before they choose it, and qualify
  the choice in words or a drawing. A send on click forces the words first or loses them.
- A second, instant send by double-click or ⌘ and a digit. A digit then Return is already two keys,
  and a second way to send brings back the stray click.
- Holding the person's comments differently on a deciding card. ADR 0038 already holds a draft
  pin's comments for Send, and shared pins and tags go as posted, so nothing changes.
