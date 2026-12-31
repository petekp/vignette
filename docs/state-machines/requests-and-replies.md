# Requests, replies and the screenshots folder: requests and replies

A request is one Send of a drawing to an agent session, and a reply is the drawing the agent sends back. This area covers the request record, the grace wait before the line leaves, the reply import that turns a reply into a card, and the folder bookkeeping (watcher, writes, caches) that keeps cards, drawings and requests in step with the files on disk.

Terms used below. A request's **line** is the text Vignette submits to the agent client. The **grace** is the wait of `ui.sendGraceSeconds` between Send and the line leaving. A **receipt** is the file the reply helper polls for the app's answer to one reply attempt. An **inventory** is one folder listing with the time it was observed (`observedAt`).

### Record.Status (explicit)

Owner: `ScreenshotRequestRecords.swift`, advanced by `ScreenshotRequests.swift`. Tests: `ScreenshotRequestsTests.testEveryLateSubmissionOutcomeLeavesClearTerminal`, `testALaunchLeavesALineTheClientHasNotAnsweredAlone`, `testQuitDoesNotWaitLongerThanItsLimitForASlowClient`, `testARequestStillPreparedAtLaunchIsClearedBecauseItsLineIsGone`, `testALaunchReplacingACopyLeavesItsWaitingSendsAlone`.

The durable record of one send. `ScreenshotRequests` writes it; the client's answer moves it.

**States**: `prepared` (stored, line not handed over), `uncertain` (handed over, no answer, also the end state of a call that never answered), `submitted` (client accepted or queued), `failed` (client refused, or the destination changed), `cleared` (terminal, takes no replies).

**Transitions**

| State | Event | Next state | Effects |
|---|---|---|---|
| none | `send` (`ScreenshotRequests.swift`) | `prepared` | record stored before the image leaves the editor, with `image.png`, and `pins.json` when the drawing has pins |
| `prepared` | `handOver`, from `run(.submit)` or `releaseHeld` | `uncertain` | `handedOver` set before the line leaves |
| `prepared`, `uncertain` | outcome accepted or queued (`recordOutcome`, via `finishSubmission` or `releaseHeld`) | `submitted` | `delivered` called |
| `prepared`, `uncertain` | outcome uncertain | `uncertain` | `delivered` called |
| `prepared`, `uncertain` | outcome not submitted or destination changed | `failed` | `delivered` called |
| `submitted` | the queue watch finds its thread gone (`looked`, `.threadGone`) | `failed` (downgrade; `recordOutcome` guards only `cleared`) | `laterAnswer` and `queueChanged` |
| any but `cleared` | `clear(_:)`: `run(clear:)`, the 50-request admission, `load` of a `prepared` record, `.discard`, a queued line taken out (`.removed`) | `cleared` | see [Clearing and cleanup](screenshots-folder.md#clearing-and-cleanup-implicit) |
| `cleared` | any outcome | — (status and detail kept) | `delivered` is still called |
| `cleared` | `clear` again | — | returns true; `cleanup` replays |
| `uncertain`, `submitted`, `failed`, `cleared` | `run(.submit)` | — (refused) | — |
| any but `cleared`, or `cleared` with a `handPick` | `renamed` | same status, new `sourceKey` | record rewritten from the in-memory status |

A failed admission in `send` deletes the new request, or sets it `cleared` with a detail when its folder cannot be deleted. `releaseHeld` records its outcomes without calling `delivered`.

**Invariants**

- `cleared` is terminal and a late outcome never reopens it. Checked by: `testEveryLateSubmissionOutcomeLeavesClearTerminal`.
- A record is `uncertain` on disk before the line leaves, so `load` never clears a delivered line as unsent. Checked by: `testALaunchLeavesALineTheClientHasNotAnsweredAlone`, `testQuitDoesNotWaitLongerThanItsLimitForASlowClient`; comment.
- `prepared` on disk at a normal launch means the line never went, so `load` clears it. Checked by: `testARequestStillPreparedAtLaunchIsClearedBecauseItsLineIsGone`.
- In-memory status equals on-disk status. Checked by: nothing. A launch that replaced a running copy can hold a stale `prepared` and write it back over the old copy's `uncertain` or `submitted`.
- `finishSubmission` runs once per request. Checked by: nothing.

**Late and concurrent answers**

- Quit before the client answers: `handOver` stores `uncertain` first; `releaseHeld` waits up to 1.5 s at quit.
- Quit while a live ink note's request is not stored yet: `LiveNoteCards.storeForQuit` stores it as `prepared` with a wait, and `releaseHeld` hands it over with the others.
- A launch that replaces a running copy leaves its waiting sends alone, and the files a request may still be stored with (`load(clearingUnsent:)`, `clearAhead`).

### SendGrace (explicit)

Owner: `SendGrace.swift`. Tests: `SendGraceTests.testACancelledSendIsDiscardedAndItsTimerDoesNothing`, `testAClearTakesAWaitingSendAndItsTimerDoesNothing`, `testTheLineGoesOnceWhenTheDeadlineComes`, `testATimerThatRunsEarlyArmsAgainForWhatIsLeft`, `testCancellingSeveralDiscardsThemInSendOrder`, `testQuitSubmitsEveryWaitInSendOrderOnce`, `ScreenshotRequestsTests.testQuitHandsAWaitingSendOverOnceWithoutTouchingCards`.

A pure reducer that holds each send's line until its deadline. `ScreenshotRequests.run(_:)` feeds it events and runs its effects.

**States**: per request id, absent or `Wait(line, deadline, length, sequence)` in `waiting` (`SendGrace.swift`). `nextSequence` orders sends. The clock is `systemUptime`.

**Transitions**

| State | Event | Next state | Effects |
|---|---|---|---|
| absent | `.sent`, grace > 0 (`ScreenshotRequests.swift`) | waiting | `.arm` |
| absent | `.sent`, grace <= 0 | absent | `.submit` now |
| waiting | `.due`, at >= deadline | absent | `.submit` (waited) |
| waiting | `.due`, early | waiting | `.arm` for what is left |
| waiting | `.cancelled(requests:)` (`unsend(file:)` in `ScreenshotRequests+Unsend.swift`: Don't send and `vignette://unsend`; `unsend(request:)`: a live ink note; `cancelSendsInGrace(of:)`: `FolderWrites.Callbacks.cancelHeld` and `fileRemoved`) | absent | `.discard`; every wait of the file, or the note's, in send order |
| waiting | `.cleared` (`clear(_:)`) | absent | `.dropped` |
| waiting | `.quit` (`releaseHeld`) | absent, all waits | `.submit` each, in send order |
| absent | `.due`, `.cancelled`, `.cleared`, `.quit` | — | — (stale, ignored; a cancel after hand-over is refused, no `.discard`) |

How `ScreenshotRequests.run` treats effects: `.arm` schedules a timer; `.submit` first checks `requests[id].status == .prepared`, then logs, calls `callbacks.released` (only when waited) and `submit`; `.discard` calls `clear` then `callbacks.cancelled`; `.dropped` calls `callbacks.cancelled` only.

**Invariants**

- A request is in `waiting` only while its record is `prepared`. Checked by: the re-check in `run(.submit)` at `ScreenshotRequests.swift`.
- A stale or doubled timer does nothing. Checked by: `SendGrace.swift`, `testACancelledSendIsDiscardedAndItsTimerDoesNothing`, `testAClearTakesAWaitingSendAndItsTimerDoesNothing`.
- The deadline never moves; an early timer re-arms. Checked by: `testATimerThatRunsEarlyArmsAgainForWhatIsLeft`.
- A cancel takes every waiting send of the file, in send order. Checked by: `testCancellingSeveralDiscardsThemInSendOrder`.
- Quit hands every wait over once, in order. Checked by: `testQuitSubmitsEveryWaitInSendOrderOnce`.
- After `.discard` or `.dropped` the record is `cleared`. Checked by: nothing. `clear` sends `.cleared` before its write, and `defer { run(stopped) }` runs even if the write throws (comment, pinned by `testClearWriteFailureKeepsStateAndOwnedFiles`). A failed clear still stops the wait and tells the card "cancelled" while the record stays `prepared`.
- A deleted file cancels its waiting send, a removal held back by `FolderWrites` included.

**Late and concurrent answers**

- The cancel path clears through `clear`, whose `.cleared` event is then a no-op (`SendGrace.swift`).

### Send bookkeeping (implicit)

Owner: `AppDelegate.swift` (`sentShots`), `ScreenshotRequests.swift` (`sendGrace`) (`watchedTurns`). Tests: `ScreenshotRequestsTests.testARenamedFileIsCancelledByItsNewName`.

Three tables that must agree about one send: which card it was sent from, which record it belongs to, and whether its wait is armed.

**States**: `sentShots[request id]` (`AppDelegate.swift`), `requests[id].sourceKey`, `sendGrace.waiting[id]` (`SendGrace.swift`), `watchedTurns` (`ScreenshotRequests.swift`). Together: no entry; waiting (`waiting` set, with `sentShots` for a card's send or `watchedTurns` for a live ink note's); handed over (`sentShots` still set until the answer).

**Transitions**

| State | Event | Next state | Effects |
|---|---|---|---|
| none | `requests.send` returns (`submit`) | `sentShots[id]` set | same main turn |
| waiting | rename (`renameCards` `AppDelegate.swift`, `ScreenshotRequests.renamed`) | same, new key | Don't send reaches the renamed card |
| cleared, holding an unsent pick (`Record.handPick`) | rename | same, new `sourceKey` | the renamed card opens on its pick |
| waiting or handed over | `delivered` (`AppDelegate.swift`) or `cancelled` | `sentShots[id]` removed | — |
| waiting | `released` | — | reads only |
| waiting | `handOver` (`ScreenshotRequests.swift`), `.discard`, `.dropped` | `watchedTurns[id]` removed | — |
| waiting | `.submit` skipped by the `prepared` guard | `watchedTurns[id]` kept | harmless leak |

**Invariants**

- `delivered` finds its `sentShots` entry because `submit` (`ScreenshotRequests.swift`) calls it through `DispatchQueue.main.async`, after `send` has returned. A line that never went is recorded as failed in `submit` at once: inside `send` with no grace, on the grace timer's turn otherwise. Checked by: `ScreenshotRequestsHandOverTests.testASendThatFailsAtOnceIsReportedAfterSendReturns`.

### Whether the message field still waits for a send (implicit)

Owner: `ScreenshotRequests+Sent.swift` (`settledFields`, `Record.fieldSettled`). Tests: `SentRecordTests.testAPictureSaysWhatItsSessionsHaveAndItsFieldLetsGoOfThoseWordsOnce`.

| State | Event | Next state | Effects |
|---|---|---|---|
| waiting | `settleField`, the newest send of the file has arrived | settled in memory | true when it carried the field's words, which then leave the field |
| waiting | `settleField`, that send is in its grace, unanswered, queued, failed or taken back | waiting | false |
| settled in memory | `keepSettledFields`, once the drawing's file is written | settled on disk | — |
| settled | `settleField` | settled | false: the field's words are a new message |

`callbacks.arrived` says a send can no longer be taken back: its client accepted it, or its queue let it go.

### Reply.Stage (explicit)

Owner: `ScreenshotRequestRecords.swift`. Tests: `ScreenshotRequestsTests.testAnImportStoppedBeforePublicationLeavesNoVisibleFile`, `testAnUnknownManagedNameIsHiddenRatherThanTreatedAsACapture`, `testAReplyIsNeverACaptureEvenAfterItIsPublished`, `testAReplyTheCommandPreparesIsAcceptedAndItsRetryMakesNoSecondCard`, `testTheSameReplyIdWithOtherBytesIsRefusedAndLeavesTheFirstAlone`, `testAClearWhileMarksAreAddedCancelsTheImportInsteadOfPublishingIt`, `testLoadReplaysClearCleanupAndCannotPublishAnUncancelledReply`, `testDeletingAPublishedReplyIsARemovalAndNotARebuild`.

The durable record of one reply, from the app accepting its bytes to its card existing. Written by `ScreenshotRequests`.

**States**: `accepted`, `reserved`, `published`, `shown`, `failed`, `cancelled`. Flags beside the stage: `deleted`, `renamedTo`, `needsOutputCleanup`, `errorCode`, `notDrawn`, `destination`. Fail codes: `reserve-failed`, `destination-unknown`, `payload-unreadable`, `destination-changed`, `copy-failed`, `draft-store-failed`, `draft-failed`, `publish-failed`, `request-cleared`.

**Transitions**

| State | Event | Next state | Effects |
|---|---|---|---|
| none | `accept` | `accepted` | payload stored, receipt written |
| `accepted` | reserve (`publishCard`) | `reserved` (or `failed` `reserve-failed`) | `destination` fixed |
| `reserved` | reserve again (recovery) | kept | continues from the reserve |
| `reserved` | `commit`, only if `stillReserved` | `published` | agent attributes written, card presented |
| `accepted` | live ink answer drawn (`publish`) | `shown` | — |
| `accepted`, `reserved` | `fail` | `failed` or `cancelled` | — |
| any but `published` or `shown` | `cleanup` | `cancelled` | `replyCancelled` the first time; `needsOutputCleanup` set; output at `destination` removed |
| `cancelled` | live answer's capture fails after a clear | `reserved` | stale copy overwrites the record |
| `cancelled` | `cleanup` | — (skipped once its output is removed and recorded) | — |
| `published`, `shown` | `cleanup` | — (untouched) | the person has the reply |
| `published` | file removed (`fileRemoved`, `reconcile`) | `published`, `deleted` true | — |
| `published` | file renamed (`renamed`) | `published`, `renamedTo` set or cleared | — |

Every `write(Reply)` calls `refreshReceipts`, so each accepted attempt's receipt follows the stage. `Reply.publication` (`ScreenshotRequestRecords.swift`) maps `deleted` to `removed`; `accepted` and `reserved` to `pending`; `published` and `shown` to `ready`; `failed` to `failed`; `cancelled` to `cancelled`.

**Invariants**

- Nothing is a card until `published`: `isVisible` fails closed for any managed name without a `published` record. Checked by: `testAnImportStoppedBeforePublicationLeavesNoVisibleFile`, `testAnUnknownManagedNameIsHiddenRatherThanTreatedAsACapture`, `testAReplyIsNeverACaptureEvenAfterItIsPublished`.
- One reply id gives at most one card; the same id with the same digest is answered from its record. Checked by: `testAReplyTheCommandPreparesIsAcceptedAndItsRetryMakesNoSecondCard`, `testTheSameReplyIdWithOtherBytesIsRefusedAndLeavesTheFirstAlone`.
- A cleared request never publishes. Checked by: `testAClearWhileMarksAreAddedCancelsTheImportInsteadOfPublishingIt`, `testLoadReplaysClearCleanupAndCannotPublishAnUncancelledReply`.
- A published file is the person's: clear never removes it, and a deletion is a removal, not a rebuild. Checked by: the guard, `testDeletingAPublishedReplyIsARemovalAndNotARebuild`.
- `cancelled` is terminal. Checked by: nothing.
- A `shown` reply stays `shown` after a clear. Checked by: `ScreenshotRequestsClearingTests.testAClearedRequestWhoseAnswerLiveInkDrewStaysDrawnAndIsPrunedAfterAWeek`.

**Late and concurrent answers**

- The same reply twice: serialized on the main actor and answered from the record; the id from another request is refused (`testAReplyIdFromAnotherRequestIsRefused`).

### Reply import pipeline (implicit)

Owner: `ScreenshotRequests.swift` (`importNext`) (`publish`) (`publishCard`) (`commit`). Tests: `ScreenshotRequestsTests.testRecoveryPublishesOneCompleteDrawingAfterInstallationWasInterrupted`, `testChangingFoldersDoesNotPruneAPublishedReplyInTheOriginalFolder`, `testAReservedReplyWithoutLocationFailsAfterStartupReadiness`.

Turns accepted replies into cards, one at a time. The app drives it from `accept`, `load` and `reconcile`.

**States**: the properties `pendingImports` (FIFO of reply ids), `importing` (one import at a time), `publicationReady` (set by the first `reconcile`), `replies[id].stage`, `requests[id].takesReplies`, the file at `reply.destination`, the stored drawing, and the outstanding `callbacks.installDrawing` and `callbacks.presentLive`. Together they are: idle (`importing` false), importing (`importing` true until the `done` callback).

**Transitions** (what a quit or crash after each step leaves)

| After step | On disk | Next launch |
|---|---|---|
| helper attempt, before `write(reply)` | maybe `payloads/<id>.png`, no record | helper reports unconfirmed; a `--retry` of the bundle is accepted fresh |
| `write(reply)` `accepted`, before receipt | record | `load` adds it to `pendingImports`; a helper retry gets "already accepted" |
| reserve | `reserved` and `destination` | `load` re-queues it; `publishCard` skips the reserve |
| PNG copy | hidden PNG in the watch folder | rewritten atomically, same bytes |
| `installDrawing` | drawing at the destination's key | `Drawings.installReply` reuses a complete checkpoint (`Drawings.swift`) |
| `commit` writes `published`, before `Agent.record` | published | card exists without agent badge or title |
| `callbacks.present` | published | the watcher already lists the file |

**Invariants**

- Imports are serial. A path that never calls `done` stalls every later import. All paths in `publishCard` call it; `presentLive` and `installDrawing` are trusted to answer exactly once (`LiveNoteCards.answer` answers `done(nil)` when the note is gone, `LiveNoteCards.swift`). Checked by: nothing.
- The reserved name is excluded from every listing until `published`. Checked by: the comment, and the Reply.Stage tests.
- `stillReserved` re-reads the stage and the request after `installDrawing` answers and again in `commit`. Checked by: the guards.
- A reply is published in the folder it was reserved in, even if the watch folder changes; `shot(at:)` keys it by its real path. `reconcile` and `prune` need `confirmsAbsence`, which needs the inventory's folder to be the file's folder (`ScreenshotWatcher+Inventory.swift`), so such a reply is never marked deleted and its request never pruned. Checked by: `testChangingFoldersDoesNotPruneAPublishedReplyInTheOriginalFolder`, `testAReservedReplyWithoutLocationFailsAfterStartupReadiness`.

**Late and concurrent answers**

- Clear during `installDrawing`: `stillReserved` stops the import; an install failure after a clear is not reported as a failure.
- A live ink answer whose capture fails after a clear: the nil branch republishes a stale copy.
- Watch folder gone: the reply fails `destination-changed`.
- `importNext` for a request cleared before the import began: skipped.
