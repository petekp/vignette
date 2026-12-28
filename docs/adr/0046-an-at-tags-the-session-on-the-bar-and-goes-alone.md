# An @ tags the session on the bar, and its comment goes alone

Status: accepted, 2026-12-25. Pete asked for the first part on 2026-12-23 and the second on 2026-12-24. It
supersedes two rules of ADR 0038: which session a tag means on a draft pin, and that a tagged comment
takes the pin's other drafts with it.

Pete had his own screenshot open. The bar showed the session "tw-fade", kept from an earlier send. He typed
`@` in a pin's comment and nothing was offered: "in this moment i expected to be able to mention the
tw-fade agent to ask it a question before giving instructions". ADR 0038 let a tag count for a session he
had picked by hand on this image, the pin's own session, or the session the image last went to. The
session on the bar was none of these, though it was the one Send would have gone to.

## What happens

On a draft pin, an `@` tags the running session the bar shows, however it got there. The field completes
the `@` to that session's name as the bar shows it, and the name is highlighted as a tag. It tells the
person where the comment will go before they press Return. On a card that offers Reply it completes
to the name of the session the card came from, since 2026-12-27: Pete tagged "@Inbox" on his own screenshot, and the
card that answered offered "@Claude" for the same session. A bare `@` and the agent's name still count everywhere they did.

On a shared pin nothing changes: a tag means the hand pick, or else the pin's own session. A start Vignette
chose must not pull a conversation away from the session that is in it.

The comment that holds the tag goes alone. Pete: "Only the tagged comment". The pin's other comments stay
drafts, in their order, and wait for Send. So a pin can be shared and still hold drafts.

After a tagged comment went, the pin's new comments, edits and Resolve go to the same session, even when
the bar moves to another one. A later Send that carries the pin to another session ends that.

Send pressed while a tagged comment waits takes it into its own line, when both go to the same session. Pete, on
2026-12-25: "Yes, send it once". Send to another session leaves it to go to the session it tags.

With no running session on the bar, `@` is plain text and the placeholder does not offer it.
`docs/rules/live-comments.md` has the rules.

## What was weighed

- Keeping the hand pick as the rule on a draft pin, with the bar's session after it. A hand pick is
  already on the bar, so one rule covers both.
- Falling back to the image's last session when the bar shows none. The comment would go to a session the
  person cannot see.
- A tag that takes the drafts along, as ADR 0038 had it, so the agent reads what the tag may be about. A
  question asked before the instructions would send the instructions too.
- A name that chooses another session, as in the message field, where `@` opens a list. ADR 0038 weighed this:
  the popover and Send would disagree about where the image goes. So "@inbox" stays plain words while the bar shows
  tw-fade.
- Leaving a waiting tagged comment out of the words a Send to another session carries. The same comment is
  carried once it has gone, so 3 seconds would decide what the other session reads.
- Sending a tagged comment on its own after Don't send. The person has just said not to send it.
- Marking a draft on a shared pin in the drawing file. The deliveries already say which comments a session
  has. A comment none of them names is a draft.

## What it costs

A tag that points at the pin's other comments reaches an agent that has not read them.

An undo that brings back a deleted draft looks like a new comment on a shared pin. `CommentDeliveries` remembers the
drafts deleted since the app started, and after a relaunch goes by the comment's time.
