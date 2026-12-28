# Live comments

A comment the person posts on a shared pin goes to an agent session as they post it, without
Send. So does a comment that tags the session with @. So do their edits, deletes, Resolve
and Reopen of what that session already has. Every other comment is a draft that waits for Send
or Reply. `pins.md` has the pins themselves, `send.md` how a line reaches a session, and ADRs 0035,
0038 and 0046 why it works this way.

- Every change the editor commits is diffed against the pins before it (`CommentChange.between`,
  called from `AnnotationController.drawingChanged`), so a post, an edit, an undo and a redo all
  count the same way. Only the person's own changes count: a comment they post, change or delete,
  an agent's comment they edit, which becomes theirs, and a Resolve or Reopen they press. A comment
  that reopens its pin is one post marked "(reopened)", not a post and a reopen. A new pin, number
  0, counts once its first comment numbers it. The opening's own load is no change
  (`AnnotationController+Opening.swift` clears `pinsBefore`).
- An edit or deletion of a pending comment goes to its original hold, even if another agent
  session has answered the pin since. Deleting a pending
  post removes it, even when its session has left the list.
- A post or edit on a draft pin that tags the session on the bar goes to that session. It is the running
  session the bar shows, however it got there: picked by hand, kept from an earlier send, or chosen by
  Vignette (`AnnotatorToolbar.Model.tagSession`, `CommentDeliveries.tagsPick`). With no session on the bar,
  one that has ended, a row Vignette would start, or the image before's target, no session is tagged and nothing goes.
- On a shared pin, a tag means the hand pick (`Model.handPick`), or else the pin's own session. A start
  Vignette chose is no hand pick, so it moves no shared pin's comments. A hand pick that has ended, or one
  Vignette would have to start, gets nothing and neither does any other session: the comment says "Not sent".
  A change of the bar moves no comment already waiting, and an undo that brings back a sent comment goes
  where the comment went. Edited so that it tags the hand pick, a comment another session has goes to the
  pick as a new one, and the other session is not told. Taking that tag back out in the wait takes the
  comment out of the pick's line (`takesBackPick`). Edited in the wait so that it names the hand pick, and
  no longer the session it waits for, a comment leaves that session's line for the pick's (`movesPick`).
- A comment that a tag sent stays with that session: its later edits and its deletion go there.
  On a pin no agent has commented on, so do the comments, Resolve and Reopen that follow, whatever the bar
  shows, until a Send or Reply that carried the pin reaches another session (`CommentDeliveries.sendArrived`).
  When that session has ended they stay on the pin, and do not fall to a session the person did not tag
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
  shared pin goes. A post or edit on a draft pin goes only when it tags the session on the bar, and the
  pin is shared from then on. Otherwise the log says `[comments] draft <name> comments=<n>: they wait for
  Send`.
- A tagged comment goes alone. The pin's other drafts stay drafts, in their order, and wait for Send, so a
  shared pin can hold drafts (ADR 0046). On such a pin, a new comment goes at once. An edit of a draft
  leaves it a draft, a tag added to it sends that one alone unless the tag goes again in the wait, and
  deleting it tells no session. An undo that brings a deleted draft back brings back a draft, after a
  relaunch too (`CommentDeliveries.bringsBackDraft`). Send carries the drafts and leaves out what that session has.
- In the wait the pin reads as shared only for its held tag. A post made on it later in the wait, and a Resolve or
  Reopen made with the tag or after it, go with it (`HeldChanges.Reason.heldTag`). A comment that arrives in the same step as
  the tag, as in a pasted pin, stays a draft. Taking the tag back out in the wait, by deleting the
  tagged comment, editing the tag out or undoing the edit that added it, takes those back out too, and
  the pin stays a draft pin (`HeldChanges.retag`). A held change stays only while a tag posted before it
  on the pin is still held. A draft looks like any comment in the popover. On a draft pin with a session
  on the bar, the field's placeholder says that `@` sends (`PinLiveComments.offersTag`,
  `PinPopover.showPlaceholder`).
- A tag is a bare `@` that is the first or the last thing in the comment with a space beside it, so
  "@ fix this" and "fix this @" go, and "wraps @ 390px" and "blurry at @2x" stay drafts. It is also `@` and
  a name, at the start of any word, in any case. The name is the session's, as the bar shows it, or its
  agent's, "Claude", "Codex" or "Antigravity". Where two match, the longer is the tag.
  `CommentTarget.tags` (`PinCommentTags.swift`) is the one rule: the popover highlights what it finds (`pin-popover.md`), and
  `CommentTarget.tagged` sends by it.
- A `TagSession` is the session an `@` tags and the names that tag it (`CommentDeliveries.tagSession`). A
  name is one line, cut at 80 characters (`TagSession.name`). A session renamed while the image is open keeps
  its earlier names as tags, so a name already typed still sends. The line's delivery keeps the names
  too, so a posted comment keeps its highlight. A card that offers Reply names its session the same way, once
  the session is listed. Until then, and on a shared pin whose session is not on the bar and was never tagged by
  name, the agent's name is the only one.
- The tag stays in the words, and it chooses no session by itself. "@inbox" while the bar shows tw-fade is
  plain words, and so is another agent's name. `pete@claude.ai`, `@claude.ai`, `@Claudette` and, for a session named "tw",
  `@tw-fade` are no tag either. A change of the bar reaches the open popover (`Model.onTagSessionChanged`).
- With no session to tag, a bare `@` is plain text, while an agent's name still says the comment was not sent.
  Adding a tag while editing a draft comment posts the comment. A tag with no session of that agent running shows "Not sent" on the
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
  replaces a held edit, an undo of a held delete takes the delete out, or becomes an edit when the session lacks its words, and a Resolve and a Reopen of the
  same pin cancel. An undo that makes a comment the agent's own again, by bringing it or its pin back
  or by taking back the person's edit of it, takes its held delete or edit out, since the diff never
  counts an agent's comment and the session never got that change (`HeldChanges.takeOutUndoneChanges`). A hold left with nothing is dropped (`[comments] held <id> went empty`). At quit
  every hold goes at once, and Vignette waits at most 0.5 s for their answers. Deleting the screenshot
  cancels its holds before its file moves (`cancelHeld`), and they stay cancelled when the file could
  not go to the Trash.
- The hold becomes one line (`HeldChanges.line`, `docs/voice-live-comments.md`). It goes through the same
  connection a send does (`AgentConnection.submit`): into the Claude Code session's inbox as a
  `.line`, into the Codex thread's queue with `codex queue`, or to the Antigravity conversation with
  `agentapi send-message`, which a running conversation takes when its turn ends. All are read between turns. No
  image goes, since the session can read the file and `vignette://comments`.
- Each line is a delivery in its own store, `comment-deliveries.json` in the app's Application
  Support folder (`CommentDeliveries`), never in Send's request records. The same store keeps the words each Send
  or Reply carried, marked with its request's id (`CommentDeliveries.sends`, `remember`), for `heard`,
  `sessionHas` and the tag's rules: no popover, report or shared pin reads them. It keeps the newest 1,000 of the two together,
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
- A Send or Reply pressed while comments wait for the same session takes the posts and edits its line
  carries out of the wait, so each goes once (`CommentDeliveries.sendCarried`). They become a delivery with the
  request's id, which follows that request (`sendChanged`, `AppDelegate.sendAnswered`): "Sending to Claude", then
  Send's own answer and reason. If the Send fails, the comment says "Not sent" and goes with the next Send. If it
  is taken back, the comment is a draft again and says nothing, as the card does. Either way, what is held
  about the comment is dropped, and a plain comment posted on its pin since is a draft again. What Send's line does not
  say, such as a deletion, a Resolve or a comment on a resolved pin, still goes on its own. A Send to another
  session takes nothing out of the wait. It carries the pin's words as always, and the tagged comment
  goes to the session it tags. A comment in the field at Command-Return is posted before Send reads the wait.
- Send and Reply leave out of their line each comment whose words now are the words the same
  session last got from a live line: the newest delivery to it that carried the comment or said it
  was deleted, a failed one aside, is `sent`, or going on its own line now, and carried these exact words, and no kept Send or
  Reply to it carried other words (`CommentDeliveries.heard`, `ScreenshotRequests.Picture.drawing`'s
  `heard`). Any such Send counts, whatever its time, since its line reaches the session only after
  its grace or a queue. So an edit made while that session was not running, which no line carried, goes with
  Send. So do older words an undo brings back after a line or a Send carried the edit, or after a
  line said the comment was deleted. A Send's own words never count as heard, but for the comments it took out of their wait, so a second Send
  carries them again. A pin left with no
  comment drops out of the line and of the send's record, and with none left the line has no pin
  words. `pins.json` and the picture still hold every pin. A queued or unconfirmed newest delivery,
  or a record with no words, does not count, so Send carries those comments again.
- In the popover, a delivered comment shows just its time. While sending, queued, unconfirmed or
  failed, it also shows "Sending to Claude", "Queued for Codex", "Not confirmed" or "Not sent"
  (`CommentDeliveries.Shown`, `PinPopover+Delivery.swift`). For a queued, unconfirmed or failed
  delivery, the reason has its own row under the comment's words. Only a queued delivery's reason
  follows a clock, since a clock says the line will still go. While the turn a comment started
  runs, light moves through the comment's tag (`PinLiveComments.workingOn`, `pin-popover.md`), and VoiceOver
  reads "Claude is working" with the comment. The light leaves when the turn ends or its watch does, and not
  when the agent answers, since an agent says what it will do before it does it. It leaves too when a newer line
  about the comment is queued or did not go. With no tag to light,
  a row under the pin's comments holds the agent's avatar, "Claude is working" and the
  system's small spinner, still at `ui.motion` 0. The row goes when the turn ends, or when the
  agent answers on the pin.
