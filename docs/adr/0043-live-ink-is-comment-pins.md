# Live ink is comment pins, not drawing

Status: accepted, 2026-12-23. Pete chose it ("Pins only", "same tool, same mechanics" as the editor) and
that drawing goes at once ("Delete drawing right away"). Supersedes the decisions in
`docs/live-ink-integration-2026-10-04.md` that a stroke becomes an ellipse or an arrow and that a tap erases.
Changes ADR 0023, whose card now carries pins and their comments in place of ink and a note, and
ADR 0024, whose rule now covers pins.

Until this decision a stroke on the live screen became an ellipse or an arrow. It joined a note after the
pen was still for 1.2 seconds, and letting go sooner took it back. Pete found circles hard to draw by hand
and forgot to let go after the wait. The editor had gained comment pins, so live ink and the editor had two
ways to say "this, here".

## What happens

- Holding live ink's keys makes the pointer the editor's Comment tool, over any app. A click drops a
  numbered pin, a drag draws a rectangle with its pin, and the comment field opens at once.
- Return sends the pins together, as one question to the agent that answers on the screen or as one card to a
  session. Letting go of the keys only gives presses back to the apps.
- A pin on the screen is a mark that carries a pin. It keeps its offset on its window (ADR 0024). It becomes
  a pin in a drawing only when it is sent to a session (ADR 0030).

The rules are in `docs/live-ink-pins.md`.

## What was weighed

- A setting for pins beside drawing. Two gestures would share one press, each click would have to guess
  which was meant, and both would need keeping up.
- Pins with a short hold before a rectangle. The editor has no such wait, and the wait was half the complaint.
- The editor's popover for the comment field. It has no target, no voice and no handover to an answer.
- Sending each pin as it is written. Several pins are often one question, and ADR 0038 already holds a draft
  pin's comments until Send.

Setup's page and the Live Ink tab's demo still draw a loop. They need new stories before a release.
