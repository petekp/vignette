# A draft pin's comments wait for Send

Status: accepted, 2026-12-14. Pete chose this design ("Agent's pins, plus @ to send"), and on
2026-12-15 a placeholder that names the tag in place of a Draft mark. On 2026-12-15 the check for
which comments Send leaves out changed from comparing times to comparing words. It
supersedes the part of ADR 0035 that sends every comment as it is posted. ADR 0046 supersedes two of
its rules: which session a tag means on a draft pin, and that a tagged comment takes the pin's other
drafts with it.

ADR 0035 sent every comment to a session as the person posted it. Pinning a screenshot of their
own, the person often writes several comments before they mean any of them to go: a list of
problems they will send together. Each one started a turn in the session, and Send carried the
same words again.

## What happens

A comment goes to the session as it is posted only on a shared pin, one the agent is in. A pin
is shared once an agent commented on it, or once a line took one of its comments to a session.
On a draft pin, any other pin, a comment waits for the toolbar's Send or Reply, which carries the
draft comments together.

A comment that tags the session's agent with @, as in `@Claude`, goes at once with the pin's
other draft comments, since the tag may be about them, and the pin is shared from then on. The
tag says only "send now": the session was the one the comment would go to anyway, until the change of
2026-12-22 below. A tag matches at the start of a word, in any case, and only the name of that
session's agent. The tag stays in the words. Adding a tag while editing a draft comment posts it.
A tag with no session running shows "Not sent" on the comment, with the reason. A draft looks
like any comment. On a draft pin, the field's placeholder says the tag.

On 2026-12-21 Pete made `@` alone enough: "in comments, you should only need to do the '@' symbol to
invoke the model". A bare `@` tags the agent when it starts or ends the comment, set off by a space. The field
highlights it and offers the agent's name after it, and the placeholder reads "Comment, or @ to send
now". The full name still counts anywhere.

On 2026-12-22 Pete chose where a tagged comment goes after the person picks another session in the
bar: "The session I picked". So the tag names the agent of the hand pick, and the comment goes to that
session. The bar still chooses the session, and the tag still says only "send now". With no hand pick,
nothing changed.

Send and Reply leave a comment out of their line only when the same session last got its current
words from a live line. The newest live line to that session that carried the comment or said it was
deleted, a failed one aside, must be `sent` and must have carried these exact words. A line that said
the comment was deleted counts too, so words an undo brings back go with Send. Any kept Send or Reply
to that session that carried other words keeps the comment in, whatever its time, since its line
reaches the session only after its grace or a queue. So `comment-deliveries.json` also keeps the words
each Send or Reply carried, marked with its request's id. A Send's own words never count as heard, so
a second Send carries them again. A record written before deliveries kept words counts as not heard.
`pins.json` and the picture still hold every pin. `docs/rules/live-comments.md` has the rules.

## What was weighed

- Every comment going, as ADR 0035 had it. An agent asking a question still gets its answer at
  once on a shared pin, but a person's own review of a screenshot started a turn per comment.
- A switch per pin or per comment. A tag is typed where the words are, needs no new control, and
  reads to the agent as being addressed.
- A "Draft" mark on each draft comment, or a row counting a pin's drafts. Pete found it extra
  information that does not help: the placeholder says what a tag does where the person types it.
- A tagged comment going alone. The agent would read a tag that points at comments it never got.
- A tag that chooses the session. The popover and Send already agree on one session per
  screenshot (ADR 0035), and a second way to choose one would let them disagree.
- Marking a pin shared in the drawing file. The deliveries and the agent's comments already say
  it, so the file format does not change. A pin whose only line failed stays a draft pin.
- Counting a comment heard when a sent line went after its words were written, by comparing times.
  An undo brings back the comment's older words with their older time, so a line that carried the
  edit still looked newer, and Send left out words the session never had. A comment's time also
  keeps only the second. Comparing the words has neither problem.
- Leaving out a comment whose line is queued or unconfirmed as well as a sent one. The session may
  never get those, so Send carries them again rather than lose them.
