# A draft pin's comments wait for Send

Status: accepted, 2026-12-14. Pete chose this design ("Agent's pins, plus @ to send"), and on
2026-12-15 a placeholder that names the tag in place of a Draft mark. It
supersedes the part of ADR 0035 that sends every comment as it is posted.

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
tag says only "send now": the session is the one `CommentTarget.destination` picks, as before. A tag matches at the start of a word, in any case, and only the name of that
session's agent. The tag stays in the words. Adding a tag while editing a draft comment posts it.
A tag with no session running shows "Not sent" on the comment, with the reason. A draft looks
like any comment. On a draft pin, the field's placeholder says the tag, as "Comment, or @Claude to
send now".

Send and Reply leave out of their line each comment a live line already took to the same session.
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
- Leaving out a comment whose line is queued or unconfirmed as well as a sent one. The session may
  never get those, so Send carries them again rather than lose them.
