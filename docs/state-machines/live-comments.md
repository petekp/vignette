# Live comments: deliveries

This file maps how a pin comment reaches an agent session as it is posted: a comment on a shared pin,
or one that tags the session. It goes on its own line, or in a Send pressed while it waits. Its rules are in `docs/rules/live-comments.md`. The terms are in [the index](../state-machines.md#terms).

### A delivery (implicit)

Owner: `PinCommentDeliveries.swift` (`CommentDeliveries`: `update`, which reaches the private `add`, `release`, `finish`, `record`, `releaseHeld`, `renamed`, `filesRemoved`); `PinCommentDeliveries+Sends.swift` (`sendCarried`, `joinSend`, `sendChanged`, `sendTakenBack`); `AppDelegate+CommentDelivery.swift` (`sendAnswered`, `sendQueueChanged`, `settleUnansweredSends`); `PinCommentDeliveries+Store.swift` (`load`, `save`); `PinCommentDeliveries+Lookups.swift` (`sharedPins`, `known`, `heardComments`, `shown`, and the session a change goes to: `candidates`, `tagSession`, `tagsPick`, `movesPick`, `takesBackPick`, and the drafts: `isDraft`, `bringsBackDraft`); `PinCommentDeliveries+Records.swift` (`Delivery`, `heard`, `sessionHas`, `remember`); `PinCommentDeliveries+Watches.swift` (`watchQueue`, `lookAgain`, `lookedAtQueue`, `watchTurn`); `PinCommentRules.swift` (`HeldChanges`, `CommentTurnWatch`). Tests: `CommentChangeTests`, `CommentDeliveryTests`, `CommentDraftTests`, `CommentPickTests`, `CommentTagTests`.

One line of comment changes for one screenshot and one session, from its first change to its last answer. A comment on a draft pin that tags no session never gets a hold, unless a tag on that pin is already held: it stays on the pin for Send or Reply (`docs/adr/0038-a-draft-pins-comments-wait-for-send.md`). A tagged one goes alone (`docs/adr/0046-an-at-tags-the-session-on-the-bar-and-goes-alone.md`), so a shared pin can hold drafts.

**States**: held (a `HeldChanges` and a timer); sending (submitted, no answer); queued (in a Codex thread's queue); sent; sent and working (the turn it started runs); uncertain; failed.

**Transitions**

| State | Event | Next state | Effects |
|---|---|---|---|
| none | `add` with no hold for the screenshot and session | held | a timer of `ui.sendGraceSeconds`; `[comments] held` |
| none | an undo brings back a draft deleted before any session heard it (`bringsBackDraft`) | none | It is a draft again, on a shared pin too. |
| none | an undo brings back a comment, or its pin, after a delete no line carried, and the session already has its words (`sessionHas`: the newest live line that did not fail, or Send or Reply, to it about the comment carried them) | none | no post goes |
| held | `update` edits or deletes a pending comment | held or none | Match the screenshot and comment id before choosing a session. Merge into the original hold, keeping its deadline. |
| held | on a shared pin, a comment some session already had, held because an edit tagged the hand pick, loses the tag or is deleted (`takesBackPick`) | held or none | `update` takes it out (`HeldChanges.takeOut`), and the change then goes where the comment was before. |
| held | a draft on a shared pin, held for a tag an edit gave it, loses the tag | held or none | `HeldChanges.retag` takes it out, and it is a draft again. |
| held | an edit makes a comment name the hand pick and no longer this session (`movesPick`) | held or none | The comment leaves this line and is held for the pick. |
| held | another change for the same session and screenshot | held | `HeldChanges.add` merges the change and keeps the deadline. |
| held | a post that tags the session on a draft pin is deleted, or an edit or undo takes its tag out | held or none | Each post, Resolve and Reopen on the pin stays only while a tag posted before it is held (`HeldChanges.retag`, `Reason.heldTag`). The rest leave, and with no tag held the pin stays a draft pin. |
| held | a comment whose deletion is held is posted again (an undo), with the words the session has (`sessionHas`) | held or none | `update` takes the deletion out (`HeldChanges.takeOutUndoneChanges`), and drops a hold left empty. |
| held | the same, with words the session does not have, from an edit that never went | held | The held deletion becomes an edit with its words, so the line never says both. |
| held | a comment whose deletion or edit is held is the agent's own again (an undo of the delete, of its pin's delete, or of the person's edit) | held or none | `update` takes the change out (`HeldChanges.takeOutUndoneChanges`) before the diff, which never counts an agent's comment, and drops a hold left empty. |
| held | a merge leaves no change | none | The hold is removed. Its timer finds nothing to release. |
| held | the timer fires, or quit (`releaseHeld`) | sending | the delivery joins the records, saved with its answer or at quit; `submit` runs off the main thread |
| held | Send or Reply stores a request to the same session whose line carries a held post's or edit's words (`joinSend`) | sending, with the request's id | Those comments leave the hold, and what the line does not say stays: a deletion, a Resolve, words changed since. A post held only for a tag that left goes on its own. No line of their own goes. |
| held | Send or Reply goes to another session | held | Nothing changes: the comment still goes to the session it tags. |
| sending or queued, in a Send | the request is answered, or its queued line is taken, held for another reason, or its thread is gone (`sendChanged`) | as Send's answer says | The reason is Send's. A failure drops what is held about its comments (`lose`). |
| sending or queued, in a Send | the request is taken back: Don't send, a clear before its line went, or the line removed in Codex (`sendTakenBack`) | none | The delivery is dropped, with the words that Send carried and what is held about its comments. They are drafts again, also when an undo brings one back. |
| sending, in a Send | the app quits | what the request's record says, at the next launch (`settleUnansweredSends`) | Uncertain where the record can't say: no answer came, or Codex took the line and may still hold it. |
| queued, in a Send | the app quits | queued, at the next launch | The queue watch of deliveries takes over from Send's, which ends with the app. |
| queued, in a Send | the request is cleared by URL or by the 50-request limit | uncertain | Codex keeps the line, and nothing watches it any more. |
| failed | a later Send or Reply that carries the comment arrives | failed | `shown` answers nil, so "Not sent" goes. |
| held | the screenshot is deleted or leaves the folder (`cancelHeld`) | none | `[comments] cancelled` |
| sending | `accepted` | sent | stored; the turn watch starts 0.5 s later |
| sending | `queued` with a line | queued | the line is stored; the queue watch starts (`QueueWatch.nextLook`) |
| sending | `uncertain` | uncertain | the reason stored |
| sending | `notSubmitted` or `destinationChanged` | failed | the reason stored |
| sending | the app quits without an answer | uncertain, at the next launch | the store's load turns it |
| queued | the app quits | queued, at the next launch | the store's load starts the queue watch again for a delivery with its line, paced by the line's age |
| queued | `taken` | sent | the turn watch starts, unless the app relaunched since the line went |
| queued | `removed` | failed | `CommentDeliveries.removedReason` |
| queued | `threadGone` | failed | `ScreenshotRequests.threadGoneReason` |
| queued | a look says why Codex holds it (`.show`) | queued | the reason stored |
| sent | the turn reads busy or awaiting the person | sent and working | `[comments] working`; light moves through the comment's tag, or with no tag the popover shows the working row |
| sent | idle after 10 s with no busy turn, no turn read (nil) at any time, or 30 min | sent | the watch ends |
| sent and working | idle or nil, or 30 min | sent | `[comments] turn ended`; the light or the row goes |
| any | a rename | the same | the hold's or delivery's file follows (`renamed`) |
| any stored | the file leaves the folder | none | dropped (`filesRemoved`) |

**Invariants**

- One hold per screenshot and session. Checked by: the lookup in `add`.
- A hold holds at most one change per comment, so its line never says a comment both was deleted and exists. Checked by: `CommentDeliveryTests.testChangesInTheWaitMergeIntoTheWordsThatGo`, and for an agent's comment `testUndoingTheDeleteOfAnAgentsCommentOrItsPinInTheWaitSendsNothing` and `testUndoingAnEditOfAnAgentsCommentInTheWaitSendsNothing`.
- An undone deletion tells the session nothing in the wait, and brings the comment back to it once the deletion went. Checked by: `CommentDeliveryTests.testAnUndoneDeletionTellsTheSessionOnlyWhatItDoesNotHave`.
- A held change on a draft pin goes only while a post that tags the session on that pin, made before it, is held with it. Checked by: `CommentDraftTests` (the deleted and the undone tag).
- A comment waiting for a session goes once: in the line of a Send to that session, or in its own. A second Send pressed before the first is answered carries it again, since the first can still fail or be taken back. Checked by: `CommentPickTests.testSendTakesTheCommentsWaitingForItsSessionAndLeavesThemToGoWhenItGoesToAnother`.
- A comment in a Send that failed or was taken back is on its pin and goes with the next Send. Checked by: `CommentPickTests.testACommentInASendThatFailedOrWasTakenBackGoesWithTheNextOne`.
- A tagged comment never takes the pin's drafts with it. Checked by: `CommentDraftTests.testATaggedCommentGoesAloneAndThePinsDraftsWaitForSendWhileWhatFollowsGoesAtOnce`.
- A comment's words go at most once per post: the diff counts a comment once, a post deleted inside the grace never goes, and an undo that brings back words the session has is no post. Checked by: `CommentChangeTests`, `CommentDeliveryTests`, `CommentDraftTests.testUndoingTheDeleteOfACommentOrPinThatWentWithSendSendsNothing`.
- An edit, delete, Resolve or Reopen goes only to a session that knows the comment or the pin (`CommentTarget.knows`). Checked by: `CommentChangeTests`, `CommentDeliveryTests`.
- A tag goes to one session or to none: on a draft pin the running session on the bar, on a shared pin the hand pick or else the pin's own. An untagged comment never follows it to another agent's pin. Checked by: `CommentPickTests`.
- What follows a comment that a tag sent, on a pin no agent commented on, goes to that session or to none, until a Send or Reply carries the pin to another (`Delivery.picks`, stored with the delivery). Checked by: `CommentPickTests.testWhatFollowsATaggedCommentStaysWithItsSessionWhenTheBarMovesUntilTheScreenshotIsSentElsewhere`.
- The light in a tag and the working row show only for the turn after the line went in. A turn already running when the line went in reads `waiting` while the line sits in the Claude Code inbox (`ClaudeCodeConnection.turn`), and a Codex line is watched for its turn only once the thread took it. Checked by: `CommentDeliveryTests.testTheWorkingRowShowsForTheTurnThatStartsAfterTheLineWentIn`.

- Send and Reply leave out a comment only when the newest delivery to that session that carried it or said it was deleted, a failed one aside, is `sent`, or going on its own line now, and carried its current words, and no kept Send or Reply to that session carried other words, whatever its time (`heard`, `sends`). A record without words counts as not heard, and a Send's own words never count as heard, but for the comments that joined it while they waited. Checked by: `CommentDraftTests`, `CommentDeliveryTests.testDeliveriesAreReadBackAfterARelaunchFollowARenameAndGoWithTheFile`.

**Late and concurrent answers**

- An answer for a delivery the file's removal dropped finds no delivery and changes nothing (`record` returns false).
- A queue or turn look after a rename finds the delivery by id, so it follows the file.

### A refusal (implicit)

Owner: `PinCommentDeliveries.swift` (`CommentDeliveries`: `refusals`, `update`, `refuse`, `add`, `sendCarried`, `renamed`, `filesRemoved`); `PinCommentDeliveries+Lookups.swift` (`shown`); `PinCommentDeliveries+Records.swift` (`Refusal`, `notRunningReason`). Tests: `CommentDraftTests`.

A comment that tags an agent while no session of that agent is running. It is kept in memory only, so a relaunch forgets it.

**States**: none; refused (the popover shows "Not sent" with `notRunningReason`, unless a hold holds the comment, which shows first).

**Transitions**

| State | Event | Next state | Effects |
|---|---|---|---|
| none | `update` with an agent's name as the tag and no session to go to, or a hand pick that is not running | refused | `refuse`; `[comments] not sent`; `changed` |
| refused | `update` changes the comment again | none, or refused again | Any change clears it first. A post or edit still tagged with no session running refuses again. |
| refused | a hold takes the comment (`add`) | none | the hold's state shows |
| refused | Send or Reply stores a request that carries it (`sendCarried`) | none | `changed`; the words it carried are kept for `heard` (`remember`). A Send that fails before the request is stored leaves it. |
| refused | a rename | refused | the refusal's file follows (`renamed`) |
| refused | the file leaves the folder | none | dropped (`filesRemoved`) |
| refused | the app quits | none | nothing is stored, so the next launch has no refusal |
