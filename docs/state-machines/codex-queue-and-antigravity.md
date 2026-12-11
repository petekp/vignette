# The toolbar and destinations: the Codex queue and Antigravity

This file continues [The toolbar and destinations: destinations and connections](destinations.md). [The toolbar](toolbar.md) has the area's introduction and terms.

A queued line is a line Vignette put in a Codex thread's queue with `codex queue`, known by the id that command printed (`QueuedLine`). Codex holds it until an engine that has the thread open starts it as a turn.

### QueueWatch (explicit, pure)

Owner: `QueueWatch` in `CodexQueue.swift`, with its inputs `QueuedLine.State`, `QueuedLine.Hold.of` and `RolloutEnd.of` in the same file. `CodexConnection.look(at:carrying:)` produces the input. Tests: `CodexQueueTests.testTheWatchSaysEachNewReasonOnceAndWaitsForTheEnginesLookBeforeSayingNothingHoldsIt`, `testWhyTheQueueHoldsTheLineFollowsTheTurnAndWhetherTheThreadIsOpen`, `testTheRolloutsEndSaysHowTheLastTurnStands`.

One queued line's watch, from the send's answer until Codex takes the line. It is a value that holds no timer. Two drivers run its looks: `ScreenshotRequests` for Send (the next machine) and `CommentDeliveries` for a pin comment ([live-comments](live-comments.md#a-delivery-implicit)).

**States**: `line` and `queued` (set once); `shown`, the reason the card shows, nil while it says Sent; `nothingSince`, since when the looks have seen nothing holding the line; `loggedUnread`; `withdrawing`, which only the driver sets and reads. `init` sets `nothingSince = queued`.

**Input**: one `QueuedLine.State` per look, from `CodexConnection.look`. The line still in `thread/queue/list` is `held`, with a `Hold` from `Hold.of(RolloutEnd, loaded:)`: a stopped last turn is `stopped`; otherwise a thread no engine has open is `notOpen`; an open one is `turnRunning`, `question`, or `nothing` for an ended turn or none read. A queue refusal that says archived is `held(.archived)`; one that says the thread is missing (`isMissing`) is `threadGone`. A line gone from the queue is `taken` when the rollout holds the request's id, or when the look carries no text; it is `removed` when the rollout lacks the id. Anything else is `unread`: no answer, another refusal, a queue longer than `AppServer.queueLimit` without the line, no rollout named, a rollout that cannot be read or is compressed, no `codex` binary, or a client with no queue.

**Transitions** (`look(_:at:)`)

| State | Event | Next state | Effect |
|---|---|---|---|
| any | `taken` | — | `.taken(wasShown: shown != nil)` |
| any | `removed` | — | `.removed` |
| any | `threadGone` | — | `.threadGone` |
| `loggedUnread` is this detail | `unread` | — | `.wait` |
| otherwise | `unread` | `loggedUnread` set | `.logUnread` |
| nothing seen for under `pickUpWithin` (15 s) | `held(.nothing)` | `nothingSince` kept, or set to now; `loggedUnread` nil | `.wait`; the card keeps the reason it showed |
| any | `held(h)`, h not `nothing` | `nothingSince` nil; `loggedUnread` nil | as the next two rows |
| `h.reason == shown` | `held(h)` past those checks | — | `.wait` |
| `h.reason != shown` | `held(h)` past those checks | `shown = h.reason` | `.show(h)` |

`nextLook(at:)` is the wait before the next look: 3 s in the first minute since `queued`, 10 s to five minutes, 30 s to half an hour, then 60 s. The terminal effects (`taken`, `removed`, `threadGone`) leave the value as it was; the driver drops it.

**Invariants**

- Each new reason is said once, and a reason that holds is not said again. Checked by: the `CodexQueueTests` watch test.
- `nothing` is said only after 15 s with nothing seen holding the line, so a line an engine takes at its next 10 s look never shows a reason. Checked by: the watch test; `ScreenshotRequestsQueueTests.testAnIdleSessionsLineStaysSentUnlessItWaitsPastTheEnginesLook`.
- A queue that keeps failing with one detail logs it once. Checked by: the watch test.
- `shown` is never cleared, only replaced. Checked by: `look`, which has no path that sets it nil.

### Send's queue watch: ScreenshotRequests.queueWatches (implicit)

Owner: `ScreenshotRequests+Queue.swift` (`lookAgain`, `look`, `looked`, `withdraw`, `withdrew`, `queuedSend(of:)`, `queuedRequest(of:)`). The watch starts in `finishSubmission` and a clear ends it in `clear` (`ScreenshotRequests.swift`); Don't send is in `ScreenshotRequests+Unsend.swift`. Tests: `ScreenshotRequestsQueueTests`.

Runs one `QueueWatch` per Send request whose line Codex holds, and redraws the card's tab as it changes.

**States**, per request id: not watched; watching (a `QueueWatch` in `queueWatches`, with one look scheduled or running); withdrawing (`withdrawing` set, a `connection.withdraw` running off the main thread). The record stays `submitted` while watched. The watches live in memory only, so a relaunch starts with none, and the tab says Sent (`docs/rules/send.md`).

**Transitions**

| State | Event | Next state | Effects |
|---|---|---|---|
| not watched | `finishSubmission`, the outcome carries a line and the record is `submitted` | watching | `shown` is a `.queued` outcome's reason, nil for `.accepted` with a line; `lookAgain` schedules a look after `nextLook` |
| watching | the timer fires (`look`) | — | goes on only while the watch has this line and the record and its connection exist; `connection.look` on a utility queue, answered on the main thread (`looked`) |
| watching | `looked`: `.wait` or `.logUnread` | watching | `[send] queue unread` for the second; `lookAgain` |
| watching | `looked`: `.show(hold)` | watching | `[send] queued … <hold>`; `callbacks.queueChanged`; `lookAgain` |
| watching | `looked`: `.taken` | not watched | `[send] taken … after=`; `queueChanged` only when the card said Queued |
| watching | `looked`: `.removed` | not watched; request cleared | `forgetSent`: when the tab names this send, it puts the newest other submitted send of the file back on its `Agent.Sent` attribute, or removes it; `clear(id, takenBack: true)`; `queueChanged` |
| watching | `looked`: `.threadGone` | not watched; record failed | `recordOutcome(.destinationChanged)`; `laterAnswer(.failed, threadGoneReason)`; `queueChanged` |
| watching | `withdraw`: Don't send, by `unsend(file:)` when this is the tab's send, the card says Queued (`shown` set) and no send in its grace is newer, or by `unsend(request:)`, which has neither condition | withdrawing | `[send] withdrawing`; `callbacks.withdrawing` takes the overlay down; `connection.withdraw` on a user-initiated queue |
| withdrawing | `withdraw` | — | refused (nil) |
| withdrawing | `looked`, any state | withdrawing | the state is not read; `lookAgain` |
| withdrawing | `withdrew`: `.removed` | not watched; request cleared | `[send] withdrawn`; `forgetSent`; `clear(id, takenBack: true)`; `queueChanged` |
| withdrawing | `withdrew`: `.alreadyTaken` | not watched | `laterAnswer(.sent, alreadyTakenReason)`; `queueChanged` |
| withdrawing | `withdrew`: `.failed` | watching | `withdrawing = false`; `laterAnswer(.queued, refusedReason)`; no new look, since the chain kept running ([toolbar-7](plausible-findings-run-to-toolbar.md#toolbar-7), fixed); `queueChanged` |
| watching or withdrawing | `clear` (`requests?clear=` or the admission limit) | not watched | the line stays in Codex's queue; `queueChanged` |

**Invariants**

- An answer applies only to its own watch: every hop compares `queueWatches[id]?.line` with the line it carried. Checked by: the guards in `look`, `looked` and `withdrew`; `testAClearEndsTheWatch`.
- While a withdrawal runs, a look's answer is not read, so the person's own delete never reads as removed in Codex. Checked by: the `withdrawing` guard in `looked`. No test answers a look during a withdrawal.
- One look is scheduled or running per watch. Checked by: `testDontSendOnALineTheSessionAlreadyTookOrCouldNotRemoveKeepsTheRequest`, after a refused Don't send.
- A clear leaves the line in Codex's queue, and only Don't send takes it out. Checked by: `clear`, which has no withdrawal. No test asserts that a clear withdraws nothing; `testDontSendTakesAQueuedLineOutAndClearsItsRequest` shows a withdrawal on Don't send.
- Don't send takes out only the line of the send the tab names. Checked by: `testDontSendTakesOutOnlyTheLineOfTheSendTheCardShows`, `testDontSendTakesOutTheLineOfTheSessionTheTabNamesWhenAnswersCameBackOutOfOrder`, `testDontSendOnASendInItsGraceLeavesAnEarlierQueuedLineAndDeletingTheFileLeavesItToo`.

**Late and concurrent answers**

- A look or withdrawal that answers after a clear or a terminal answer finds no watch and is dropped. A withdrawal's `alreadyTaken` dropped this way tells the card nothing; the clear has already redrawn the tab.
- A look started before or during a withdrawal that answers after the withdrawal failed is read as usual, since `look` does not check `withdrawing`: it says where the line was at that look.
- A watch has no end of its own. A line behind a stopped turn, or one whose looks stay `unread`, is looked at on the `nextLook` schedule, every 60 s once it has waited half an hour, until Codex lets go of it or a clear.
- `.threadGone` fails the send, though `CodexConnection.submit` reads the same answer, right after `codex queue` found the thread, as a failed look ([toolbar-9](plausible-findings-run-to-toolbar.md#toolbar-9)).

### AntigravityConnection listing and LastRead (implicit)

Owner: `AntigravityConnection.swift` (`destinations(including:)`, `conversations(from:including:)`, `LastRead`); the hub file and the calls in `AntigravityServer.swift` (`find`, `call`). Tests: `AntigravityConnectionTests.testAListingTheServerDoesNotAnswerKeepsTheConversationsItLastRead`, `testNoRunningServerListsNothingAndAFailedListIsEmpty`, `testTheHubOfTheRunningServerIsFoundAndALeftoverOneIsSkipped`, `testAHubFileWhoseKeysChangedIsUnreadableAndNamesTheKeysNotTheirValues`, `testTheListHoldsTopLevelConversationsNamedAndPlacedAsTheAppShowsThem`.

Lists conversations from the Antigravity app's language server. `keepsList` is false, so `SessionListing` keeps no list for Antigravity. The connection keeps its own last read instead, for a server that answers slowly. `AppDelegate.connections` holds the one `AntigravityConnection`, and copies of it share its `LastRead`.

**States**: the hub, read afresh by `find` on every listing, send and turn read: `hub` (the newest hub file whose `pid` runs), `none` or `unreadable`. `LastRead`, under one lock: `listed`, the ids of the last listing that answered, and `conversations`, each conversation last read, by id.

An answer (`AntigravityServer.Answer`) is `ok`, `refused` with a status, or `unreachable`: no connection, or no answer within `timeout` plus 1 s, when the task is cancelled. `mayAnswerLater` is true for `unreachable` and for a refusal with a status of 500 or above.

**Transitions** (`destinations(including: ids)`)

| State | Event | Next state | Effects |
|---|---|---|---|
| any | `find` gives `none` or `unreadable` | empty | `forgetAll`; answers no conversations |
| any | `ListConversations` answers a list | `listed` is its ids; each listed conversation kept | each id not listed is read with `GetConversation` |
| — | that read answers a conversation | it is kept | added to the answer |
| — | that read gets no answer or a server error | — | the kept copy, if any, added without its run state |
| — | that read gets anything else | that id forgotten | not added |
| any | the listing gets no answer or a server error | — | `[antigravity] list failed: …; kept <n>`; answers the last listing's conversations, then each of `ids` read before, all without run state, and makes no further call |
| any | the listing is refused otherwise, or answers no list | — | `[antigravity] list failed`; answers none; `LastRead` is unchanged |

The answer then drops archived conversations and those with a `parentID`, and makes each an `AgentDestination`, placed by its project file (`AntigravityServer.project`), read once per project per call when the file parses, and again for each conversation when it does not.

**Invariants**

- A run state is shown only from an answer of this call. Checked by: `testAListingTheServerDoesNotAnswerKeepsTheConversationsItLastRead`.
- A failed listing waits on no further call. Checked by: the same test.
- A closed app's conversations are not kept. Checked by: the same test, through `find` finding no hub. A hub file left by a closed app whose `pid` another process now holds keeps them ([toolbar-8](plausible-findings-run-to-toolbar.md#toolbar-8)).
- `conversations` keeps every conversation read since the hub was last missing, including those gone from the listing. Only `forgetAll` and a read by id that answers a refusal that `mayAnswerLater` does not cover, or no conversation, remove one. Checked by: nothing. A failed listing reads only the last listing's ids and the ids asked for, so the rest are never shown.

**Late and concurrent answers**

- Two listings can run at once, since an ask with ids runs apart from a joined ask (`SessionListing`). `LastRead` locks each read and write, and the listing that answers last sets `listed`.
- Each call holds a pool thread for up to `timeout` plus 1 s.

### AntigravityConnection: submit and turn (implicit)

Owner: `AntigravityConnection.submit(_:to:)` and `turn(of:)`; `AntigravityServer.agentapi`, `sendArguments` and `environment`. Tests: `AntigravityConnectionTests.testASendChecksTheConversationThenRunsAgentapiWithTheLineAsOneArgument`, `testASendSaysWhyOnTheCardWhenItCannotReachTheConversation`, `testAgentapiFailingOrTakingTooLongIsSaidOnTheCard`, `testTheTurnIsTheConversationsRunState`.

Takes one line for a conversation, on a pool thread through the protocol's default `submit(_:to:watchingTurn:completion:)`. It is linear and holds no state between sends.

**States**: hub looked for; conversation checked (`GetConversation`, `AddressGuard.preflight`); `agentapi send-message` running (`sendTimeout`, 15 s); an outcome.

**Transitions**

| State | Event | Outcome | Reason on the card |
|---|---|---|---|
| start | the address is not an Antigravity conversation | `notSubmitted(.noAgent)` | `SubmissionOutcome.internalReason` |
| start | no hub, `gemini` set and the app runs (`appIsRunning`) | `notSubmitted(.noAgent)` | `unreachable` |
| start | no hub otherwise, including a hub file that does not parse | `destinationChanged` | `notRunning` |
| hub | `GetConversation` answers no conversation | `notSubmitted(.sendFailed)` | `unreachable` |
| hub | it answers an archived one | `destinationChanged` | `archived` |
| hub | a 404 with Connect's `not_found` | `destinationChanged` | `notFound` |
| hub | another refusal | `notSubmitted(.sendFailed)` | `noAnswer` for a status of 500 or above, else `unreachable` |
| hub | no answer | `notSubmitted(.sendFailed)` | `noAnswer` |
| checked | no `agentapi` | `notSubmitted(.noAgent)` | `noCommand` |
| checked | `agentapi` did not start | `notSubmitted(.sendFailed)` | `notStarted` |
| running | no exit in 15 s | `uncertain` | `unconfirmed` |
| running | a non-zero exit | `notSubmitted(.sendFailed)` | its output, quoted |
| running | exit 0 | `accepted` | — |

`turn(of:)` finds the hub and calls `GetConversation` afresh. `RUN_STATE_RUNNING` and `RUN_STATE_CANCELLING` read busy, `RUN_STATE_IDLE` idle, and anything else or any failure nil. `reportsTurns` is true, so a pin comment's turn watch ([live-comments](live-comments.md#a-delivery-implicit)) and live ink's `NoteCardWait` ([live-ink-responders-and-notes](live-ink-responders-and-notes.md)) read it.

**Invariants**

- A line goes only to a conversation the server has now and that is not archived, since `agentapi` takes any id and exits 0. Checked by: the check in `submit`; `testASendSaysWhyOnTheCardWhenItCannotReachTheConversation`.
- Nothing holds a line while the app is closed: the send fails. Checked by: the no-hub branch; `testASendSaysWhyOnTheCardWhenItCannotReachTheConversation`.
- The line is one argument. Checked by: `testASendChecksTheConversationThenRunsAgentapiWithTheLineAsOneArgument`.

**Late and concurrent answers**

- The window between the check and `agentapi` is open, as for every `preflight` address (`AddressGuard`). What `agentapi` does with a conversation archived or deleted in that window is unverified.
- A line sent while the conversation's turn runs waits for that turn, and the send reads accepted. Antigravity has no queue watch: `look` and `withdraw` are the protocol's defaults, so Don't send has nothing to take back once the grace ends.
- `Subprocess.run` stops an `agentapi` that outlives 15 s with SIGTERM, then SIGKILL. Whether the line went first is unknown, hence `uncertain`.
