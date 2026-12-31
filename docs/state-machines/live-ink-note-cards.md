# Live ink: asks and responders: note cards

This file continues [Live ink: asks and responders: asks](live-ink-asks.md), which has the area's introduction and terms.

### LiveNoteCards (implicit)

Owner: `LiveNoteCards.swift`. Tests: none (the pure parts are tested under `NoteCardWait`; `compare` by `LiveInkTests.testEachNoteOfAWindowIsComparedOnItsOwnPart`; the window-in-front check, `isInFront`, by `NoteCardWaitTests.testOnlyTheFrontAppsFrontWindowOnTheScreenIsInFront`).

Glue between `ScreenshotRequests` and `NoteCardGroups`. After a person sends a live-ink note to a session, it watches the session's turn, then draws the result: a look at the window again, a result card, "Done", or the session's own reply.

**States**: `notes[request]` (`Note`: shot, destination, title, window, ink, `before`, `resultCard`), `waits` (`NoteCardGroups`), `timer` (0.5 s; started on `.watchTurn`, stops itself when nothing is watched), `readingTurns` (one read in flight), `hold` (`EventHold<Input>`), `windowUse` (`LiveNoteWindowUseWatch`, which follows the notes that have a `before`). A note on Herdr's window has no `before` (`LiveNoteCards.before`).

**Events**: `Input`: `.event(NoteCardGroups.Input)`, `.looked(...)`, `.answer(record, answer, done)`. Callbacks from `ScreenshotRequests` (wired at `AppDelegate.swift`): `released` (only for a send that had a grace), `cancelled` (Don't send, or the request cleared while held), `delivered` (once the client answered), `presentLive` (a reply with a `LiveAnswer`; replies import one at a time and `done` must be called once or the import queue stalls).

`EventHold.send` (`AnnotationRun.swift`) appends the input; if one is being handled it returns, else it drains in order. Direct calls (`released`, `cancelled`, `delivered`) first read or mutate `notes`, then queue.

**Transitions**: `handle` maps the input, runs the actions, drops notes whose wait is gone and clears `before` for notes no longer watching or looking again.

**Invariants**

- `done` of `.answer` is called exactly once on every path (`handle`, `runNote`, `drawFresh`, `drawOnResultCard`). Checked by: nothing.
- A note whose `.sent` is still in `hold` is not registered: `delivered` reads `waits[request]?.delivered` before the queued events, and `handle`'s prune ignores unregistered notes (`registered`). Checked by: the guards.
- A window capture held in `Note.resultCard` is released when the note is pruned, but pruning runs only at the end of `handle`, so after the last note it can stay in memory. Checked by: nothing.
- A reply that arrives while the result card is being written goes on the sent picture, not the result card. Checked by: nothing.

**Late and concurrent answers**

- `.answer` for a note that is not registered or is gone: `done(nil)`.
- A result card for a group whose lead note is gone: `guard … let lead = notes[ids[0]]` returns.
- Overlapping turn-read ticks: `readingTurns`.

### NoteCardWait (explicit)

Owner: `LiveNoteCardWait.swift`, with `Phase`. Tests: `NoteCardWaitTests.testAnyOrderOfEventsEndsTheWaitOnce`, `NoteCardGroupsTests.testAHeldNoteWatchesNoTurnUntilItsLineIsReleased`, `NoteCardGroupsTests.testACancelledHeldNoteIsNeverWaitedFor`, `NoteCardWaitTests.testANoteIsForgottenOnlyOnceDeliveredAndOver`, `testAFailedDeliveryEndsTheWaitSilently`, `testAWindowInFrontSaysDoneAndALateAnswerGoesOnAFreshCapture`, `testATurnCutShortSaysHowWithNoLookAndALateAnswerGoesOnAFreshCapture`, `testTheCardSaysTheSessionWaitsOnThePersonUntilItGoesOn`, `testTheCardStopsSayingTheSessionWaitsWhenTheWatchEnds`, and the `NoteCardGroups` tests.

The wait of one sent note. It decides when the note's turn is over and what to draw.

**States**: `Phase`: `unsent` (initial, never stored), `watching(TurnWatch)`, `unwatched(sent)`, `lookingAgain`, `resultCard(made)`, `seenByPerson(looked)`, `cutShort(ended)`, `over`. Flags `delivered`, `isQueued` (the session holds the note, and its turn has not been seen to start), and `awaitingPerson` (the card says the session waits on the person).

**Events**: `sent`, `delivered(failed, queued)`, `turn(turn, replied)`, `lookedAgain(outcome)`, `cardFailed`, `answer`.

**Transitions**

| State | Event | Next state | Effects |
|---|---|---|---|
| `unsent` | `sent`, route reports turns | `watching` | `watchTurn` |
| `unsent` | `sent`, route does not | `unwatched` | `stopWaiting` |
| `watching` | `turn` `.stillWaiting` | — | — |
| `watching`, no turn seen to start | `delivered(queued: true)` | `delivered`, `isQueued = true` | `sayQueued` |
| `watching`, `isQueued` | `turn` reading `busy` or `awaitingPerson` | `isQueued = false` | `turnStarted`, before what the reading says of the person |
| `watching`, not `awaitingPerson` | `turn` reading `awaitingPerson` | `awaitingPerson = true` | `sayAwaitingPerson`, after the phase's own effects |
| `watching`, `awaitingPerson` | `turn` reading `waiting`, `busy`, `idle` or `cutShort` | `awaitingPerson = false` | `clearAwaitingPerson`, after the phase's own effects |
| `awaitingPerson` | any event that leaves `watching` | `awaitingPerson = false` | `clearAwaitingPerson`, before the phase's own effects |
| `watching` | `turn` `.ended`, no before-picture | `over` | `turnEnded`, and `replyIsTheResult` or `sayDone` |
| `watching` | `turn` `.ended`, with before-picture | `lookingAgain` | `turnEnded`, `lookAgain` |
| `watching` | `turn` `.cutShort` | `cutShort`, or `over` if replied | `turnEnded`, and `sayCutShort` or `replyIsTheResult` |
| `watching` | `turn` `.stoppedWaiting` | `over` | `stopWaiting` (+ `replyIsTheResult` if replied) |
| `lookingAgain` | `lookedAgain` replied | `over` | reply |
| `lookingAgain` | `lookedAgain` `cardMade` | `resultCard` | — |
| `lookingAgain` | `lookedAgain` `noCard` | `over` | `sayDone` |
| `lookingAgain` | `lookedAgain` `windowInFront` | `seenByPerson` | `windowInFront`, `sayDone` |
| `lookingAgain` | `lookedAgain` `personUsedWindow` | `seenByPerson` | `personUsedWindow`, `sayDone` |
| `resultCard` | `cardFailed` | `over` | `sayDone` |
| `watching`, `unwatched`, `lookingAgain`, `resultCard`, `seenByPerson`, `cutShort` | `delivered(failed: true)` | `over` | none (silent) |
| any | `delivered` | `delivered = true` | — |
| `watching`, with window | `answer` | `watching` | `drawReplyOnFreshCapture` |
| `watching` without window, `lookingAgain`, `over` | `answer` | unchanged | `drawReplyOnSentPicture` |
| `resultCard`, within 30 min | `answer` | `resultCard` | `drawReplyOnResultCard` |
| `resultCard`, later | `answer` | `over` | `drawReplyOnSentPicture` |
| `seenByPerson` or `cutShort`, within 30 min | `answer` | unchanged | fresh capture if there is a window, else sent picture |
| `seenByPerson` or `cutShort`, later | `answer` | `over` | `drawReplyOnSentPicture` |
| `unwatched`, within 3 min | `answer` | `unwatched` | fresh capture if there is a window, else sent picture |
| `unwatched`, later | `answer` | `over` | `drawReplyOnSentPicture` |

`isFinished(at:)` needs `delivered`. `over` is finished at once, `unwatched` after 3 min, `resultCard`, `seenByPerson` and `cutShort` after 30 min. `lookingAgain` is never finished.

**Invariants**

- A note ends once, with a card, Done or the reply, after one look. Checked by: `testAnyOrderOfEventsEndsTheWaitOnce` (single wait only).
- A held note watches no turn until released, and a cancelled held note is never waited for. Checked by: `testAHeldNoteWatchesNoTurnUntilItsLineIsReleased`, `testACancelledHeldNoteIsNeverWaitedFor`.
- One look and one card per turn end; notes sent minutes apart end together; a reply is its own result. Checked by: `NoteCardGroupsTests` and `NoteCardGroupsEndingTests`.
- `drawReplyOnResultCard` only after a card exists. Checked by: the random test, which asserts `madeCard` equals phase `resultCard`. That is weaker than the need (the card file exists).
- The card says the session waits on the person only while the note is watched, and stops saying it before anything else the wait says. Checked by: `testTheCardStopsSayingTheSessionWaitsWhenTheWatchEnds`.

### LiveNoteWindowUse (implicit)

Owner: `LiveNoteWindowUse.swift`, fed by `LiveNoteWindowUseWatch.swift`. Tests: `LiveNoteWindowUseTests`.

Which waiting notes' windows the person has pressed, scrolled or typed in since each note went.

**States**: `windows[request]`, `kinds[request]` (the first use, kept until the note is let go), `stay` (the front window, since when, the last key count, and when a press that counts was seen), `panelsBefore`.

**Transitions**

| State | Event | Next state | Effects |
|---|---|---|---|
| any | `follow` with a new note | `stay` and `panelsBefore` cleared | the watch listens |
| any | `follow` without a note | its `kinds` entry goes | the watch stops when every note left is used |
| not used | `used` on its window (a press or a scroll) | used | — |
| any | `look` with the keys in Vignette, a modifier held or a new panel over the window | `stay` cleared | — |
| any | `look` at another window, or more than 1.5 s after the last | `stay` starts again | — |
| `stay` for 1.05 s | `look` with a higher key count | `typedAt` set | — |
| `typedAt` for 1.05 s | `look` | used, by typing | — |

### TurnWatch (implicit)

Owner: `LiveNoteCardWait.swift`, `read`. Tests: `LiveInkTests.testATurnSeenToStartEndsOnceItHasBeenIdleTwoSeconds`, `testABusyMomentBetweenTurnsStartsTheIdleSpellOver`, `NoteCardWaitTests.testWaitingOnThePersonIsABusyTurn`.

Decides from readings of a session (`waiting`, `busy`, `awaitingPerson`, `idle`, `cutShort`, or nil when it cannot tell) whether its turn has ended, and whether it was cut short.

**States**: `seenBusy`, `idleSince`, `since`.

**Transitions**

| State | Event | Next state | Effects |
|---|---|---|---|
| any | reading `waiting` | `seenBusy`, `idleSince`, `since` reset | `.stillWaiting` |
| any | reading `busy` or `awaitingPerson` | `seenBusy = true`, `idleSince` cleared | `.stillWaiting` |
| `seenBusy` | reading `idle` or `cutShort` | `idleSince ?? now` | after 2 s of either, `.ended` or `.cutShort`, as the last reading says |
| any | reading nil, or `idle` or `cutShort` before `seenBusy` | — | `.stillWaiting` |
| any | a reading that does not end the turn, past its limit | — | `.stoppedWaiting`: 3 min after `since` on nil, or on `idle` or `cutShort` before `seenBusy`, 30 min after `since` on `busy` or `awaitingPerson`, 30 min after the ask on `waiting` |

**Invariants**

- A nil reading does not reset an idle spell, so `idle, nil, idle` can end the turn without 2 s of continuous idle. Checked by: nothing.

### NoteCardGroups (explicit)

Owner: `LiveNoteCardGroups.swift`. Tests: `NoteCardGroupsTests` (which notes end together), `NoteCardGroupsEndingTests` (how a look ends them, `testAChangeInTheWindowInFrontMakesNoCard` among them) and `NoteCardGroupsRandomTests` (any order of events).

Holds the waits of all sent notes and decides which note makes the result card when several end together.

**States**: `held[request]` (in its grace, not yet a wait), `entries[request]` (a `NoteCardWait` plus session, window and sequence).

**Events** (`Input`): `sent`, `held`, `released`, `cancelled`, `delivered`, `turns`, `looked`, `cardFailed`, `answer`. Each but `held` and `cancelled` is routed to the entry's `NoteCardWait`. `looked` resolves one maker (the first changed, unreplied, compared member whose window the person has not used since it went) and one `makeResultCard`. There is none when the look found the window in front (`inFront`: every member the card would have answered gets `windowInFront`), or when the person used the window since every changed member went (`used`: those members get `personUsedWindow`, and the rest `noCard`). `sayDone` never brings a card back onto the screen. Every `sayCutShort` is quiet but the one of each session's newest note (`sayingCutShortOnce`). Finished entries are pruned at the end of every `handle`.

**Invariants**

- Entries are pruned only when an input arrives, so a finished `resultCard` can outlive its 30 min until then. Checked by: nothing.

**Late and concurrent answers**

- A line released twice: `held.removeValue`.
- A reading for a note that ended since the tick started: `guard … entry.wait.isWatching`.
- A `lookedAgain` for a note whose send failed during the look: the `looking` filter on `isLookingAgain`, `testANoteWhoseSendFailedDuringTheLookIsLeftOut`.

### RolloutTurns and CodexTurns (implicit)

Owner: `CodexRollout.swift`. Tests: `CodexRolloutTests`.

Reads a Codex session's rollout file to say whether the session is waiting, busy or idle, for `TurnWatch`.

**States**: per thread `Watch`: `turns` (`RolloutTurns`: `pending` lines, `openTurn`, `openTurnHeard`, `questions`, `owesBusy`, `cutShort`, `unreadable`), `path`, `offset`, `partial`, `grew`, `asked`, `askAfter`, `loaded`, `logged`, `quietTurn`.

**Events**: `sending(line)`, `unsent(line)`, `queued(line, as:)` and `removed(queued)` (a line taken back out of the queue is unsent), `turn(of:)` (every 0.5 s tick, off the main thread), rollout lines. `reading()` gives `waiting` (a line not yet seen), `busy`, `awaitingPerson` (the open turn has a `request_user_input` with no output yet), `idle`, `cutShort` (the last turn to end was aborted, or its `task_complete` carries an `error`), or nil when unreadable. Unreadable stays nil until restart, so `.idle` never comes after it.
