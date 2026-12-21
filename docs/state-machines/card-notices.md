# The corner and the stack: card notices

This file continues [The corner and the stack: the corner](corner.md), which has the area's introduction.

### CardNotices and its posting timers (explicit value, implicit timers)

Owner: `CardNotices.swift`, held as `StackModel.notices` (`StackModel.swift`); timers in `ThumbnailController.post`. Tests: `CardNoticesTests.testEachNoticeReplacesTheOneBefore`, `testAFailedSendIsShownAfterACopyMadeWhileItWaited`, `testAnEarlierTimerLeavesALaterNoticeUp`, `testAnAnswerToAnEarlierSendIsDropped`, `testAFailedReplyWaitsBehindALaterSendButNotAFinishedOne`, `testWhatACardNobodySeesComesBackFor`, `testHolds`, `testNoticesAreKeptPerFile`, `testASendInItsGraceWaitsAndReleaseMovesItOnToSending`, `testACancelledSendLosesItsNoticeAndTheWaitForAnAnswer`, `testCancellingAnEarlierSendLeavesALaterOneInItsGrace`, `testACopiedNoticeGivesTheCountdownBackWhenItExpires`, `testANoticeOnAFileRenamedDuringItsHoldStillExpires`, `testAReleaseUnderACopiedLeavesNothingToShowWhenTheCopiedExpires`, `testTheGraceRemainingIsClampedToTheSendsOwnLength`, `testALineReleasedAndAnsweredTogetherStillShowsSending`, `testASessionWaitingOnThePersonComesBackAfterACopiedAndGoesWhenItGoesOn`, `testWentOnLeavesALaterNoticeUp`.

A value that holds the one notice each card shows, such as "Copied" or a send's state, and the send each card still waits on. The controller turns its `hold` into a timer that calls `expire`.

**States**: `shown: [ScreenshotKey: (id, Notice)]`, `awaitingAnswer: [ScreenshotKey: SendNotice]`, `awaitingPerson: [ScreenshotKey: SendNotice]`, `lastID`. `Notice` is `.copied`, `.notCopied`, `.notSaved`, `.shown(Shown)` or `.send(SendNotice)`. `SendNotice.State` is `inGrace`, `sending`, `sent`, `queued`, `uncertain`, `failed`, `replyFailed`, `awaitingPerson`, `done`. A notice "explains" when it carries a reason; it holds three times as long.

Events (`post`): `copied`, `notCopied`, `notSaved`, `shown`, `unshown`, `sending`, `released`, `cancelled`, `answered`, `withdrawing`, `later`, `replyFailed`, `awaitingPerson`, `wentOn`, `finished`. Also `expire(_ id: Int)`, `rename(from:to:)` and `name(_:of:)` (a session list's answer names the sender in the shown notices that lack one). The controller's senders are `showCopied` (`showCopied(_:after:)` posts it once a rendering succeeds) and `showFailed` (`ThumbnailController.swift`), and `showNotCopied`, `showNotSaved`, `showSending`, `released`, `cancelled`, `delivered`, `withdrawing`, `later`, `awaitingPerson`, `wentOn`, `finished` and `replyFailed` in `ThumbnailController+Notices.swift`, called from `AppDelegate`.

**Transitions**

| State | Event | Next state | Effects |
|---|---|---|---|
| any | `copied`, `notCopied`, `notSaved` | `shown[file]` replaced with a new id | hold 1x, or 3x if it explains |
| any | `shown` | `shown[file]` replaced with a new id | no hold: it goes with the card's shown state |
| `shown[file]` is a `.shown` notice | `unshown` | that notice expired | — |
| any other | `unshown` | — | — |
| any | `replyFailed`, `finished` | as above when no later send waits; else — | hold; — |
| any | `sending` | `awaitingAnswer[file]` set, `awaitingPerson[file]` cleared; `shown` replaced; state `inGrace` if a grace is given | no hold |
| a later send than `r` waits | `awaitingPerson(r)` | — | — (dropped) |
| otherwise | `awaitingPerson(r)` | `awaitingPerson[file]` set; `shown` replaced | no hold; a card that was not seen comes up and leaves after 3x |
| `awaitingPerson[file]` is `r` | `wentOn(r)` | cleared; `shown` cleared if it still shows that notice | — |
| any other | `wentOn(r)` | — | — |
| waiting request is `r` and `inGrace` | `released(r)` | waiting state becomes `sending`; `shown` updated only if it still shows that send | — |
| any other | `released(r)` | — | — |
| `shown` and waiting are both `r` | `cancelled(r)` | both cleared | — |
| waiting request is not `r` | `answered(r)` | — | — (dropped) |
| waiting request is `r`, card unseen, state does not explain | `answered(r)` | waiting cleared; matching `shown` cleared | — |
| waiting request is `r`, otherwise | `answered(r)` | waiting cleared; new state shown | hold |
| `shown[file]` is the send `r` | `withdrawing(r)` | cleared | — |
| another request is waiting | `later(r, ...)` | — | — (dropped) |
| no request, or `r`, is waiting | `later(r, ...)` | new state shown, for more to say after an answer | hold, 3x if it explains |
| `shown[file].id != id` | `expire(id)` | — | — (ignored) |
| `shown[file].id == id` | `expire(id)` | cleared; a waiting send `inGrace` is shown again, else a session still waiting on the person | no timer |
| any | `rename(old, new)` | `shown`, `awaitingAnswer` and `awaitingPerson` keys move | — |

**Invariants**

- One notice per file, the newest wins. Checked by: `testEachNoticeReplacesTheOneBefore`.
- A failed send is shown after a copy made while it waited. Checked by: `testAFailedSendIsShownAfterACopyMadeWhileItWaited`.
- An earlier timer leaves a later notice up. Checked by: `testAnEarlierTimerLeavesALaterNoticeUp`.
- An answer to an earlier send is dropped. Checked by: `testAnAnswerToAnEarlierSendIsDropped`. The written rule "a failure is never lost" disagrees for a re-sent card. ([corner-10](plausible-findings-run-to-toolbar.md#corner-10))
- The grace countdown returns when a covering Copied expires. Checked by: `testACopiedNoticeGivesTheCountdownBackWhenItExpires`.
- A notice moved by `rename` still expires. Checked by: `CardNoticesTests.testANoticeOnAFileRenamedDuringItsHoldStillExpires`: `expire` takes only the notice's id (**fixed**, [corner-1](findings.md#corner-1)).
- `awaitingAnswer` entries for files that left, the controller's timer wiring and the `seen` computation. Checked by: nothing.

**Late and concurrent answers**

- A timer that fires after a newer notice: the id token in `expire`, `CardNotices.swift`.
- A late `released`, `cancelled` or `answered`: compared by request id.
- An answer for a card nobody sees: the unseen-card rule.
- `finished` and `replyFailed` defer to a later waiting send.
- A file renamed after a send: `sentShots` follows the rename in `AppDelegate`.
