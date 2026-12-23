# Live comments

A comment the person posts on a shared pin goes to an agent session as they post it, without
Send. So does a comment that tags the session's agent with @. So do their edits, deletes, Resolve
and Reopen of what that session already has. Every other comment is a draft that waits for Send
or Reply. `pins.md` has the pins themselves, `send.md` how a line reaches a session, and ADRs 0035
and 0038 why it works this way.

- Every change the editor commits is diffed against the pins before it (`CommentChange.between`,
  called from `AnnotationController.drawingChanged`), so a post, an edit, an undo and a redo all
  count the same way. Only the person's own changes count: a comment they post, change or delete,
  an agent's comment they edit, which becomes theirs, and a Resolve or Reopen they press. A comment
  that reopens its pin is one post marked "(reopened)", not a post and a reopen. A new pin, number
  0, counts once its first comment numbers it. The opening's own load is no change
  (`AnnotationController+Opening.swift` clears `pinsBefore`).
- An edit or deletion of a pending comment goes to its original hold, even if another agent
  session has answered the pin since. `CommentDeliveries.update` matches the screenshot and
  comment id before looking for a destination. An edit keeps the deadline. Deleting a pending
  post removes it, even when its session has left the list.
- A post or edit that tags the agent of the session the person picked by hand in the bar goes to that
  session (`AnnotatorToolbar.Model.handPick`, `CommentDeliveries.tagsPick`), whatever session the
  screenshot or the pin was with (Pete, 2026-12-22: "The session I picked"). A start Vignette chose is
  no hand pick. A picked session that has ended, or one Vignette would have to start, gets nothing and
  neither does any other: the comment says "Not sent". A pick changes no comment already waiting, and an
  undo that brings back a sent comment goes where the comment went. Edited so that it tags the pick, a
  comment another session has goes to the pick as a new one, and the other session is not told. Taking
  that tag back out in the wait takes the comment out of the pick's line (`takesBackPick`).
- A comment that went to a hand pick stays with that session: its later edits and its deletion go there.
  On a pin no agent has commented on, so do the comments, Resolve and Reopen that follow, until a Send or
  Reply that carried the pin reaches another session (`CommentDeliveries.sendArrived`). When that session has ended
  they stay on the pin, and do not fall to the last session, which the person did not pick
  (`CommentDeliveries.candidates`, `Delivery.picks`). On a pin an agent commented on, an untagged
  comment goes to that agent's session, as below.
- For other changes, `CommentTarget.candidates` gives the pin's own session, the
  newest agent comment on it that named one, then the screenshot's last session
  (`AppDelegate.lastSession`, `CommentTarget.last`). That is the session showing it in this opening,
  then the newest of the sessions its comments, its sends and its reply came from, then the session
  that pushed it. It goes only while the annotator's session list holds that session running
  (`DestinationChoice.Answer.list`, a row with no `start`). Nothing starts a session for a
  comment. With no running session it stays on the pin, and the log says
  `[comments] stay <name> changes=<n>: no session they go to is running`.
- A pin is shared once an agent commented on it, a reply's `--comments` and `show --pins`
  included, or once a line that did not fail named it or holds one of its comments
  (`CommentTarget.isShared`, `CommentDeliveries.update`). Any other pin is a draft pin. A post on a
  shared pin goes. A post or edit on a draft pin goes only when it tags the agent, and the pin is
  shared from then on. Otherwise the log says `[comments] draft <name> comments=<n>: they wait for
  Send`. A tagged comment that goes takes the pin's other drafts with it, in the same line and
  ahead of it, since the tag may be about them (`CommentDeliveries.draftItems`). In the wait the pin
  reads as shared only for its held tag: a post, Resolve or Reopen on it goes with the tag, as the
  drafts do (`HeldChanges.Reason`). Taking the pin's last tag back out in the wait, by deleting the
  tagged comment, editing the tag out or undoing the edit that added it, takes all of them back out,
  and the pin stays a draft pin (`HeldChanges.retag`). A comment that loses its tag while another
  tag on the pin is held stays, like the drafts that tag took along. A draft looks like
  any comment in the popover. On a draft pin, the field's placeholder says that `@` sends
  (`CommentDeliveries.tag`, `pin-popover.md`).
- A tag is a bare `@` that is the first or the last thing in the comment with a space beside it, so
  "@ fix this" and "fix this @" go, and "wraps @ 390px" and "blurry at @2x" stay drafts. It is also `@` and
  the agent's name, "Claude", "Codex" or "Antigravity", at the start of any word, in any case.
  `CommentTarget.tags` (`PinCommentTags.swift`) is the one rule: the popover highlights what it finds (`pin-popover.md`), and
  `CommentTarget.tagged` sends by it. With no session the comment would go to, a bare `@` is plain text, while a
  name still says the comment was not sent. A name tags only the agent of the hand pick, or with none, of the session the comment would go
  to, so `pete@claude.ai`, `@claude.ai` and `@Claudette` are no tag, and neither is another agent's
  name. With a Codex session picked on a pin Claude is in, `@codex` goes to the pick, and `@claude` is
  plain words in a reply to that Claude session. The popover's agent is the same one
  (`CommentDeliveries.agent`), and a pick reaches the open popover (`Model.onHandPickChanged`). The tag
  stays in the words, and it chooses no session by itself. Adding one while editing a draft
  comment posts the comment. A tag with no session of that agent running shows "Not sent" on the
  comment, with `CommentDeliveries.notRunningReason`, and logs `[comments] not sent <name>: it tags
  <client> and no session of it is running`. No delivery is stored for it, and the comment waits
  for Send. "Not sent" goes when the comment changes again, or once Send or Reply has stored a
  request that carries it (`CommentDeliveries.sendCarried`). A Send that fails before then leaves it.
- A post goes as above. An edit or delete goes only to a session that got that comment, has it
  waiting or wrote it. A Resolve or Reopen goes only to a session that knows a comment on the pin
  (`CommentTarget.knows`, `CommentDeliveries.known`). A session never hears about a comment it
  never saw. A failed delivery does not count. An undo that brings back a comment, or its pin, after
  a delete no line carried is no new post when the session it would go to already has its words:
  the newest record to it about the comment, a live line that did not fail or a Send or Reply, carried them
  (`CommentDeliveries.sessionHas`). A Send whose line failed after its request was stored still
  counts, and the comment goes with the next Send, since `heard` reads only live lines.
- Changes wait `ui.sendGraceSeconds`, Send's grace, from the first one, held per screenshot and
  session (`CommentDeliveries.add`, `HeldChanges`). The wait does not restart. During it, an edit
  of a held post changes the post's words, a delete of a held post takes both out, a delete
  replaces a held edit, an undo of a held delete becomes an edit, and a Resolve and a Reopen of the
  same pin cancel. An undo that makes a comment the agent's own again, by bringing it or its pin back
  or by taking back the person's edit of it, takes its held delete or edit out, since the diff never
  counts an agent's comment and the session never got that change (`HeldChanges.takeOutUndoneChanges`). A hold left with nothing is dropped (`[comments] held <id> went empty`). At quit
  every hold goes at once, and Vignette waits at most 0.5 s for their answers. Deleting the screenshot
  cancels its holds before its file moves (`cancelHeld`), and they stay cancelled when the file could
  not go to the Trash.
- The hold becomes one line (`HeldChanges.line`): "From the user:", what changed, pin by pin,
  then where in brackets, with each pin's id, the comment's id and its place in percent. It names the
  screenshot's path and the skill's `references/live-comments.md`. It goes through the same
  connection a send does (`AgentConnection.submit`): into the Claude Code session's inbox as a
  `.line`, into the Codex thread's queue with `codex queue`, or to the Antigravity conversation with
  `agentapi send-message`, which a running conversation takes when its turn ends. All are read between turns. No
  image goes, since the session can read the file and `vignette://comments`.
- Each line is a delivery in its own store, `comment-deliveries.json` in the app's Application
  Support folder (`CommentDeliveries`), never in Send's request records. A delivery holds the
  screenshot's path, the session, the comments it carried and their words, each comment it said was
  deleted, the pins it named, when, its status
  (`sending`, `sent`, `queued`, `uncertain`, `failed`), why, and the line a Codex queue holds.
  A record written before deliveries kept words has none. The same store keeps the words each Send
  or Reply carried, marked with its request's id (`CommentDeliveries.sends`, `remember`), for `heard`
  and `sessionHas` only: no popover, report or shared pin reads them. It keeps the newest 1,000 of the two together,
  so no Send's words go while an older line stays. A delivery still `sending` when the app starts reads `uncertain`,
  since its answer was lost. A delivery still `queued` with its line is watched again at launch, as
  often as the line's age calls for, until it is `sent` or `failed`. A rename moves the screenshot's
  deliveries and its Sends' words, and a file that leaves the folder drops them and its holds. The log says
  `[comments] <status> <id> <session> comments=<n> <detail>`.
- A Codex line waits in the queue until the thread takes it (`QueueWatch`, as Send's does). Taken,
  it is `sent`. Taken back out of the queue in Codex, it fails, saying so
  (`CommentDeliveries.removedReason`). A thread that is gone fails it with Send's reason.
- After a line is `sent`, Vignette reads the session's turn (`AgentConnection.turn`) 0.5 s later
  and then every second (`CommentTurnWatch`). A busy turn is the comment's, since a session takes a
  line only between turns, and logs `[comments] working`. The watch ends when that turn ends, when
  no turn starts within 10 s, or after 30 min.
- Send and Reply leave out of their line each comment whose words now are the words the same
  session last got from a live line: the newest delivery to it that carried the comment or said it
  was deleted, a failed one aside, is `sent` and carried these exact words, and no kept Send or
  Reply to it carried other words (`CommentDeliveries.heard`, `ScreenshotRequests.Picture.drawing`'s
  `heard`). Any such Send counts, whatever its time, since its line reaches the session only after
  its grace or a queue. So an edit made while that session was not running, which no line carried, goes with
  Send. So do older words an undo brings back after a line or a Send carried the edit, or after a
  line said the comment was deleted. A Send's own words never count as heard, so a second Send
  carries them again. A pin left with no
  comment drops out of the line and of the send's record, and with none left the line has no pin
  words. `pins.json` and the picture still hold every pin. A queued or unconfirmed newest delivery,
  or a record with no words, does not count, so Send carries those comments again.
- In the popover, a delivered comment shows just its time. While sending, queued, unconfirmed or
  failed, it also shows "Sending to Claude", "Queued for Codex", "Not confirmed" or "Not sent"
  (`CommentDeliveries.Shown`, `PinPopover+Delivery.swift`). For a queued, unconfirmed or failed
  delivery, the reason has its own row under the comment's words, `ui.pinNoteGap` below them, in the
  small text and the secondary label colour, from the name's left edge. A queued delivery's reason
  follows a small clock, as its card's notice has one, the name gap after it, so the row reads as the
  working row does. An unconfirmed or failed one has no symbol, since a clock says the line will still go. While the turn it started
  runs, a row under the pin's comments holds the agent's avatar, "Claude is working" and the
  system's small spinner, still at `ui.motion` 0. The row goes when the turn ends, or when the
  agent answers on the pin. A delivery's change reaches the open popover
  (`AnnotationController.commentDeliveriesChanged`, `EditorView.refreshLiveComments`).
- `vignette://comments` gives each comment a `delivered` list, oldest first: `agent`,
  `session`, `to` (the session's name), `at` and `status` (`PinCommentsReport`). It is empty for
  a comment no line carried.
