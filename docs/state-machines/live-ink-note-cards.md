# Live ink: asks and responders: note cards

This file continues [Live ink: asks and responders: asks](live-ink-asks.md), which has the area's introduction and terms.

### LiveNoteCards (implicit)

Owner: `LiveNoteCards.swift`. Tests: none (the pure parts are tested under `NoteCardWait`; the window-in-front check, `isInFront`, by `NoteCardWaitTests.testOnlyTheFrontAppsFrontWindowOnTheScreenIsInFront`).

Glue between `ScreenshotRequests` and `NoteCardGroups`. After a person sends a live-ink note to a session, it watches the session's turn, then draws the result: a look at the window again, a result card, "Done", or the session's own reply.

**States**: `notes[request]` (`Note`: shot, destination, title, window, ink, `before`, `resultCard`), `waits` (`NoteCardGroups`), `timer` (0.5 s; started on `.watchTurn`, stops itself when nothing is watched), `readingTurns` (one read in flight), `hold` (`EventHold<Input>`).

**Events**: `Input`: `.event(NoteCardGroups.Input)`, `.looked(...)`, `.answer(record, answer, done)`. Callbacks from `ScreenshotRequests` (wired at `AppDelegate.swift`): `released` (only for a send that had a grace), `cancelled` (Don't send, or the request cleared while held), `delivered` (once the client answered), `presentLive` (a reply with a `LiveAnswer`; replies import one at a time and `done` must be called once or the import queue stalls).

`EventHold.send` (`AnnotationRun.swift`) appends the input; if one is being handled it returns, else it drains in order. An event sent from inside a handler runs after the current one finishes. Direct calls (`released`, `cancelled`, `delivered`, `unsend`) first read or mutate `notes`, then queue.

**Transitions**: `handle` maps the input, runs the actions, drops notes whose wait is gone and clears `before` for notes no longer watching or looking again.

**Invariants**

- `done` of `.answer` is called exactly once on every path (`handle`, `runNote`, `drawFresh`, `drawOnResultCard`). Checked by: nothing.
- A note whose `.sent` is still in `hold` is not registered: `delivered` reads `waits[request]?.delivered` before the queued events, and `handle`'s prune ignores unregistered notes (`registered`). Checked by: the guards.
- A window capture held in `Note.resultCard` is released when the note is pruned, but pruning runs only at the end of `handle`, so after the last note it can stay in memory ([asks-3](plausible-findings-requests-to-live-ink.md#asks-3)). Checked by: nothing.
- A reply that arrives while the result card is being written goes on the sent picture, not the result card ([asks-4](plausible-findings-requests-to-live-ink.md#asks-4)). Checked by: nothing.

**Late and concurrent answers**

- `.answer` for a note that is not registered or is gone: `done(nil)`.
- A result card for a group whose lead note is gone: `guard … let lead = notes[ids[0]]` returns.
- Overlapping turn-read ticks: `readingTurns`.

### NoteCardWait (explicit)

Owner: `LiveNoteCardWait.swift`, with `Phase`. Tests: `NoteCardWaitTests.testAnyOrderOfEventsEndsTheWaitOnce`, `NoteCardGroupsTests.testAHeldNoteWatchesNoTurnUntilItsLineIsReleased`, `NoteCardGroupsTests.testACancelledHeldNoteIsNeverWaitedFor`, `NoteCardWaitTests.testANoteIsForgottenOnlyOnceDeliveredAndOver`, `testAFailedDeliveryEndsTheWaitSilently`, `testAWindowInFrontSaysDoneAndALateAnswerGoesOnAFreshCapture`, `testTheCardSaysTheSessionWaitsOnThePersonUntilItGoesOn`, `testTheCardStopsSayingTheSessionWaitsWhenTheWatchEnds`, and the `NoteCardGroups` tests.

The wait of one sent note. It decides when the note's turn is over and what to draw.

**States**: `Phase`: `unsent` (initial, never stored), `watching(TurnWatch)`, `unwatched(sent)`, `lookingAgain`, `resultCard(made)`, `seenInFront(looked)`, `over`. Flags `delivered`, and `awaitingPerson` (the card says the session waits on the person).

**Events**: `sent`, `delivered(failed)`, `turn(turn, replied)`, `lookedAgain(outcome)`, `cardFailed`, `answer`.

**Transitions**

| State | Event | Next state | Effects |
|---|---|---|---|
| `unsent` | `sent`, route reports turns | `watching` | `watchTurn` |
| `unsent` | `sent`, route does not | `unwatched` | `stopWaiting` |
| `watching` | `turn` `.stillWaiting` | — | — |
| `watching`, not `awaitingPerson` | `turn` reading `awaitingPerson` | `awaitingPerson = true` | `sayAwaitingPerson`, after the phase's own effects |
| `watching`, `awaitingPerson` | `turn` reading `waiting`, `busy` or `idle` | `awaitingPerson = false` | `clearAwaitingPerson`, after the phase's own effects |
| `awaitingPerson` | any event that leaves `watching` | `awaitingPerson = false` | `clearAwaitingPerson`, before the phase's own effects |
| `watching` | `turn` `.ended`, no before-picture | `over` | `turnEnded`, and `replyIsTheResult` or `sayDone` |
| `watching` | `turn` `.ended`, with before-picture | `lookingAgain` | `turnEnded`, `lookAgain` |
| `watching` | `turn` `.stoppedWaiting` | `over` | `stopWaiting` (+ `replyIsTheResult` if replied) |
| `lookingAgain` | `lookedAgain` replied | `over` | reply |
| `lookingAgain` | `lookedAgain` `cardMade` | `resultCard` | — |
| `lookingAgain` | `lookedAgain` `noCard` | `over` | `sayDone` |
| `lookingAgain` | `lookedAgain` `windowInFront` | `seenInFront` | `windowInFront`, `sayDone` |
| `resultCard` | `cardFailed` | `over` | `sayDone` |
| `watching`, `unwatched`, `lookingAgain`, `resultCard`, `seenInFront` | `delivered(failed: true)` | `over` | none (silent) |
| any | `delivered` | `delivered = true` | — |
| `over` | `delivered(failed)` | — (ignored) | — |
| `watching`, with window | `answer` | `watching` | `drawReplyOnFreshCapture` |
| `watching` without window, `lookingAgain`, `over` | `answer` | unchanged | `drawReplyOnSentPicture` |
| `resultCard`, within 30 min | `answer` | `resultCard` | `drawReplyOnResultCard` |
| `resultCard`, later | `answer` | `over` | `drawReplyOnSentPicture` |
| `seenInFront`, within 30 min | `answer` | `seenInFront` | fresh capture if there is a window, else sent picture |
| `seenInFront`, later | `answer` | `over` | `drawReplyOnSentPicture` |
| `unwatched`, within 3 min | `answer` | `unwatched` | fresh capture if there is a window, else sent picture |
| `unwatched`, later | `answer` | `over` | `drawReplyOnSentPicture` |

`isFinished(at:)` needs `delivered`. `over` is finished at once, `unwatched` after 3 min, `resultCard` and `seenInFront` after 30 min. `lookingAgain` is never finished.

**Invariants**

- A note ends once, with a card, Done or the reply, after one look. Checked by: `testAnyOrderOfEventsEndsTheWaitOnce` (single wait only).
- A held note watches no turn until released, and a cancelled held note is never waited for. Checked by: `testAHeldNoteWatchesNoTurnUntilItsLineIsReleased`, `testACancelledHeldNoteIsNeverWaitedFor`.
- One look and one card per turn end; notes sent minutes apart end together; a reply is its own result. Checked by: `NoteCardGroupsTests` and `NoteCardGroupsEndingTests`.
- `drawReplyOnResultCard` only after a card exists. Checked by: the random test, which asserts `madeCard` equals phase `resultCard`. That is weaker than the need (the card file exists), see [asks-4](plausible-findings-requests-to-live-ink.md#asks-4).
- Nothing bounds `lookingAgain` in time. Checked by: nothing.
- The card says the session waits on the person only while the note is watched, and stops saying it before anything else the wait says. Checked by: `testTheCardStopsSayingTheSessionWaitsWhenTheWatchEnds`.

**Late and concurrent answers**

- Delivery before or after the end, in either order: `testANoteIsForgottenOnlyOnceDeliveredAndOver` and the random test.

### TurnWatch (implicit)

Owner: `LiveNoteCardWait.swift`, `read`. Tests: `LiveInkTests.testATurnSeenToStartEndsOnceItHasBeenIdleTwoSeconds`, `testABusyMomentBetweenTurnsStartsTheIdleSpellOver`, `NoteCardWaitTests.testWaitingOnThePersonIsABusyTurn`.

Decides from readings of a session (`waiting`, `busy`, `awaitingPerson`, `idle`, or nil when it cannot tell) whether its turn has ended.

**States**: `seenBusy`, `idleSince`, `since`.

**Transitions**

| State | Event | Next state | Effects |
|---|---|---|---|
| any | reading `waiting` | `seenBusy`, `idleSince`, `since` reset | `.stillWaiting` |
| any | reading `busy` or `awaitingPerson` | `seenBusy = true`, `idleSince` cleared | `.stillWaiting` |
| `seenBusy` | reading `idle` | `idleSince ?? now` | `.ended` after 2 s idle |
| any | reading nil | no change (falls to the limits case) | after 3 min with no turn seen, or 30 min busy, waiting on the person or waiting: `.stoppedWaiting` |

**Invariants**

- A nil reading does not reset an idle spell, so `idle, nil, idle` can end the turn without 2 s of continuous idle ([asks-7](plausible-findings-requests-to-live-ink.md#asks-7)). Checked by: nothing.

### NoteCardGroups (explicit)

Owner: `LiveNoteCardGroups.swift`. Tests: `NoteCardGroupsTests` (which notes end together), `NoteCardGroupsEndingTests` (how a look ends them, `testAChangeInTheWindowInFrontMakesNoCard` among them) and `NoteCardGroupsRandomTests` (any order of events).

Holds the waits of all sent notes and decides which note makes the result card when several end together.

**States**: `held[request]` (in its grace, not yet a wait), `entries[request]` (a `NoteCardWait` plus session, window and sequence).

**Events** (`Input`): `sent`, `held`, `released`, `cancelled`, `delivered`, `turns`, `looked`, `cardFailed`, `answer`. Each is routed to the entry's `NoteCardWait`. `looked` resolves one maker (the first changed, unreplied, compared member), one `makeResultCard`, or none when the look found the window in front (`inFront`: every member the card would have answered gets `windowInFront`), and a `sayDone` for each other note made quiet except the newest (`sayingDoneOnce`). Finished entries are pruned at the end of every `handle`.

**Invariants**

- A held note is not in `entries`, so `.turns` skips it. Checked by: `testAHeldNoteWatchesNoTurnUntilItsLineIsReleased`.
- Entries are pruned only when an input arrives, so a finished `resultCard` can outlive its 30 min until then ([asks-3](plausible-findings-requests-to-live-ink.md#asks-3)). Checked by: nothing.

**Late and concurrent answers**

- A line released twice: `held.removeValue`.
- A reading for a note that ended since the tick started: `guard … entry.wait.isWatching`.
- A `lookedAgain` for a note whose send failed during the look: the `looking` filter on `isLookingAgain`, `testANoteWhoseSendFailedDuringTheLookIsLeftOut`.

### RolloutTurns and CodexTurns (implicit)

Owner: `CodexRollout.swift` (`RolloutTurns`) and `CodexRollout.swift` (`CodexTurns`). Tests: `CodexRolloutTests` (not mapped in detail).

Reads a Codex session's rollout file to say whether the session is waiting, busy or idle, for `TurnWatch`.

**States**: per thread `Watch`: `turns` (`RolloutTurns`: `pending` lines, `openTurn`, `openTurnHeard`, `questions`, `owesBusy`, `unreadable`), `path`, `offset`, `partial`, `grew`, `asked`, `askAfter`, `loaded`, `quietTurn`.

**Events**: `sending(line)`, `unsent(line)`, `turn(of:)` (every 0.5 s tick, off the main thread), rollout lines. `reading()` gives `waiting` (a line not yet seen), `busy`, `awaitingPerson` (the open turn has a `request_user_input` with no output yet), `idle`, or nil when unreadable. Unreadable stays nil until restart, so `.idle` never comes after it.
