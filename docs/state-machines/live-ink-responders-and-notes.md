# Live ink: asks and responders: responders and the note popover

This file continues [Live ink: asks and responders: asks](live-ink-asks.md), which has the area's introduction and terms.

### LiveResponders (implicit)

Owner: `LiveResponders.swift`. Tests: none.

Owns one `LiveResponder` per agent and remembers what picture each has been sent.

**States**: `all[client]`; `conversing` (set at each `ask`; reset by `stop`); `pictures[client]` = (conversation number, subject, text signature, line ids sent). `content(of:)` records the picture as sent when the ask is written (`LiveResponder.sendNext` calls `ask.content`). Hooks: `status.onCodexSignIn`, `status.onCodexSigningOut`, `willTerminate`.

**Invariants**

- A follow-up about the same window and text sends no picture, and the answer may name only lines already sent (`linesSent`). Holds because `pictures` is keyed by the responder's `conversation` number, which changes with every new process. Checked by: nothing.
- `cancel()` goes to every agent. Safe because only one ask is ever with a responder. Checked by: nothing.

### ClaudeDriver (implicit)

Owner: `ClaudeDriver.swift`. Tests: none.

Speaks Claude Code's streaming JSON through a `JSONLinesProcess`.

**States**: `process`, `report`, `warmingUp`, `sawInit`, `partial`. The warm-up result moves it to `ready`; a turn's `input_json_delta` pieces append to `partial`; a `result` line gives `answered` or `turnFailed`. `interrupt()` writes a control request; its end is a `result` line. `send` resets `partial`.

**Invariants**

- `sawInit` (no tool but `StructuredOutput`, no MCP server) must be true before `ready`, else `refused(.onceBinaryChanges)`. Checked by: nothing.

### JSONLinesProcess (implicit)

Owner: `JSONLinesProcess.swift`. Tests: `JSONLinesProcessTests`.

A child process read and written as lines. Lines hop to the main thread with `DispatchQueue.main.async` and check `relay.onLine` there. `stop()` nils both callbacks, terminates, and closes stdin on the writer queue.

**Late and concurrent answers**

- A write to a dead process: SIGPIPE is disabled, the error is logged and `onEnd` reports, `JSONLinesProcess.swift`.
- A line of output that is not a JSON object: logged as `[live-ink] responder output not JSON`, cut to 200 bytes, and not reported.

### CodexDriver and CodexRun (explicit phase inside an implicit machine)

Owner: `CodexDriver.swift`; the run is `CodexRun` at `CodexDriver.swift`, with `Phase`. Tests: `CodexDriverTests`, for the account check only.

Runs a Codex thread through `AppServerSession`, after an isolation check against a local provider.

**States**: `Phase`: `starting`, `checking(thread, model)`, `warming(thread)`, `ready(thread)`. Other state: `turn` (id from `turn/started`), `interruptOnStart`, `firstTurn`, `partial`, `usage`, `lastError`, `check` (local provider), `session`, `catalogClaim`.

**Transitions**

| State | Event | Next state | Effects |
|---|---|---|---|
| `starting` | `launch` (main hop after provider port and catalog), `initialized`, `listed`, `thread/start` reply | `checking` | — |
| `checking` | `checked` reads the provider's recorded request bodies; any refusal | stops | `.refused(.onceBinaryChanges)` |
| `checking`, no ask waiting | `checked` clean | `warming` (a second thread) | warm-up turn |
| `checking`, ask waiting (`askWaiting()`) | `checked` clean | `ready` | warm-up skipped, `firstTurn = true`, `report(.ready)`; a failed first turn fails the start (`firstTurnFailed`) |
| `warming` | `turn/completed`, status `completed` | `ready` | `report(.ready)` |
| `starting`, `checking`, `warming` | a call fails, or the turn ends with another status | — | `.startFailed` |
| `ready` | `turn/started`, deltas, `turn/completed` on the ask thread | `ready` | `answerSoFar`, `answered` or `turnFailed` |
| any | `ended` | — | reported to the responder |

**Invariants**

- Only the ask thread's `turn/completed` completes asks (`notified`, `case .ready(let thread) where onThread == thread`, `CodexDriver.swift`). Checked by: nothing.
- `send` does nothing unless `phase == .ready` (`guard case .ready`). `LiveResponder` only sends after `.ready`. Checked by: nothing.

**Late and concurrent answers**

- After stop: `run` is dropped; every callback is weak (`WeakRun`, `[weak self]`).
- A stopped start's catalog write: `CatalogClaim` withdraws it under one lock (`CodexIsolation.swift`).
- The provider's `ready` fires once: `Once` (`CodexIsolation.swift`).

### ResponderStatus (implicit)

Owner: `ResponderStatus.swift`. Tests: none.

Tells live ink, Settings and Setup which agents can answer, and runs Codex sign-in and sign-out.

**States**: `availability[client]` (`checking`, `ready`, `notInstalled`, `signedOut`); `signIn` (`idle`, `waiting`, `signingOut`, `failed(reason)`); `login`; `claudeAsked`, `claudeAsking`.

**Events**: `check` (off-thread read, then a main-thread write; sent when live ink turns on, when a note opens and an agent could not answer, when Settings' Live Ink tab appears or its window becomes key, and when Setup shows a live ink page), `startSignIn`, `cancelSignIn`, `signOut`, the login outcome.

**Transitions**

| State | Event | Next state | Effects |
|---|---|---|---|
| `login == nil` | `startSignIn` | `waiting` | starts `CodexLogin`; with `login != nil` it does nothing |
| `waiting` | signed in | `idle` | `availability[.codex] = .ready`, `onCodexSignIn(true)` calls the responder's `restart(whenIdle:)` |
| `waiting` | cancelled | `idle` | — |
| `waiting` | failed | `failed(reason)` | — |
| not `signingOut` | `signOut` | `signingOut` | `onCodexSigningOut()` calls `LiveResponder.stop(failingAsks: true)` at once; logout runs off-thread (up to 15 s) |
| `signingOut` | logout done | `idle` | `availability = .signedOut`, `onCodexSignIn(false)` |
| any | `check` result lands | — | `availability[client] = found`, unconditionally. A check that read before a sign-in or sign-out can overwrite its result |

**Invariants**

- Only one login at a time. Checked by: the `login == nil` guard.
- A check result is not ordered against a sign-in result. Checked by: nothing.

### CodexLogin (implicit)

Owner: `CodexSignIn.swift`. Tests: none.

One Codex sign-in or sign-out process. **States**: `done` (completion, once), `session`, `loginID`, `limit` timer (15 s to start, 10 min for the sign-in).

**Invariants**

- `finish` is the one exit. It clears `done` first, so cancel, completion, process end and the timer cannot report twice. Checked by: the `guard let done` at `CodexSignIn.swift`.

**Late and concurrent answers**

- A notification for a login id that is not the current one: ignored by `notified`.
- Port 1455 taken: refused before starting.
- A test launch on the person's own home: `CodexSignIn.defaultHome` is nil (`Launch.isOnPersonsHome`), so it fails before starting, "no Codex home in a test launch".

### LiveNotePopover (implicit)

Owner: `LiveNotePopover.swift`. Tests: `LiveNoteChoiceTests.testALiveNoteKeepsItsWholeListAndItsTargetOverALaterPartialAnswer` (its session list), `SessionMenuFilingTests.testALiveNoteWordsItsTargetAgainWhenAStartRowArrivesAndTheTargetStays` (its target's words), `LiveNoteChoiceTests.testALiveNoteNamesTheRuleItsTargetStartedOn` (the rule it starts on).

The note panel a person types into. Created at `showNote` (`LiveInk+Note.swift`).

**States**: flags `revealed`, `sent`, `closing`, `handingOver`, `standsAside`, `menuOpen`, `opened`, plus `inkOpacity`, `target`, and `choice` (`TargetChoice`: the hand pick, the list, what the note knows of its window in `facts`, and the rule the target started on).

**Transitions**

| State | Event | Next state | Effects |
|---|---|---|---|
| created | `reveal` | `revealed` | grows out of its pin |
| `revealed` | `send` (Return) with words, to an agent that answers on the screen | `sent` | settles into the conversation's look, keys returned |
| `revealed` | `send` (Return) with words, to a session | `sent` | keys returned; settles after `quickSend`, or at `handOver` if that comes first |
| `revealed` | `send` with empty words | `closing` | `dismiss` |
| `revealed` | `send` with words, no ink, not by the pointer (`mayAsk`) | `revealed` | beep |
| `sent` | `handOver(when:)` | `closing`, `handingOver` | delayed `ready`, then close |
| `handingOver` | `close` | `closing`, `handingOver = false` | closes; the delayed `ready` does not run (`handingOver = false`, `guard handingOver`) |
| any but `closing` | `dismiss`, `close` | `closing` | closes |
| `closing` | `put`, `takeKeys`, `send`, `hang`, `follow`, `standAside`, `setSessions` | — (ignored) | — |
| `sent` | `put`, `takeKeys`, `send`, `setSessions` | — (ignored) | — |
| `choice.candidates` complete | `setSessions` with an incomplete answer, such as the first answer of the listing a return of the keys starts | — (ignored, `DestinationChoice.replacesList`) | — |
| `choice.candidates` nil or incomplete, or the answer complete | `setSessions` | `choice.candidates` replaced | the list and the target chosen again (`DestinationChoice.choose`); a target that stays is worded again over the new list (`wordTarget`), its prompt untouched |
| not `sent` or `closing` | `facts` changed (`LiveInk.learn`: the checkout serving the page, the ink on Herdr's window) | `choice.facts` replaced | the target chosen again over the same list (`TargetChoice.resolve`), so it can move after the note is shown; a hand pick stays |

**Invariants**

- Exactly one of `handOver`, `close`, `dismiss` ends the note. Checked by: the `closing`/`sent` guards.
- During `sent`, Esc and Return do not reach the note: `LiveInk` already set `note = nil` (`letGoOfNotePanel`, `LiveInk+Note.swift`), so Esc goes to `cancelAsk` when Esc has a step. An `onAsk` failure calls `close` (`LiveInk+Note.swift`). Checked by: nothing.
