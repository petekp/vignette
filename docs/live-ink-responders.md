# Live ink's responders

A responder is an agent Vignette keeps running to answer live ink on the screen. There are two:
Claude Code's and Codex's. Each sees only what an ask sends it and has no tools. ADR 0026 records
why Codex answers too. `docs/live-ink.md` has the rest of live ink's rules, and
`docs/live-ink-setup.md` says what a note says when an agent cannot answer.

| Part | Where |
| --- | --- |
| Both responders: which can answer, the conversation, what each has been sent | `LiveResponders.swift` |
| What both share: one ask at a time, the limits, the idle stop, stopping one turn | `LiveResponder.swift` |
| Claude Code's process | `ClaudeDriver.swift` |
| Codex's process, its switches and its isolation check | `CodexDriver.swift`, `CodexIsolation.swift` |
| Whether each can answer, which live ink, Settings and setup all read | `ResponderStatus.swift`, from each driver's `availability()` and `problem(_:)` |
| Codex's sign-in | `CodexSignIn.swift`, and its row in Settings and setup in `ResponderStatus.swift` |
| The note's target and its menu | `LiveNoteTarget.swift`, `LiveNotePopover+Targets.swift` |
| The prompt both share, and how much of a reply is shown | `LiveResponderPrompt.swift`, `LiveAnswerReply.swift` |

## Which one answers

- A note's target starts on a session when one of the rules in `docs/live-ink-sessions.md`
  applies. Otherwise `DestinationChoice.noteTarget` chooses the first available option below.
  1. The responder the last ask went to, until the screen is cleared (`LiveResponders.conversing`).
  2. The responder of the agent used last, among those that can answer
     (`DestinationChoice.responder`). This is the same rule Send uses for "used last".
  3. The first running session once every client has answered afresh. Only a person starts a session.
  4. The first responder, which then says why it cannot answer.
- So a conversation never moves to the other agent by itself. The target menu lists both
  responders above the sessions, as "Claude, on the screen" and "Codex, on the screen", so a person
  can aim one note at the other. A reply from an answer's button or its Reply field goes to the
  agent that gave the answer.
- A script's `live-ink-ask` with no session asks the open note's responder, else the one a new note
  starts on, with the sessions taken to be none (`LiveInk.noteAgent`).
- Codex is offered unless its check found no `codex`. A responder that is not installed or not
  signed in cannot be picked. Its row says why in its tooltip, and under its name on macOS 14.4 and
  later. One whose process stopped can be picked, and starts again at the next ask, unless the
  isolation check refused that same binary, `claude` or `codex`.
- A note aimed at a responder that cannot answer says why. When the other can answer, the note then
  names it: "Codex can answer instead."

## Claude Code's

- `ClaudeDriver` runs one `claude -p` process in stream-json mode, with `--safe-mode --tools ""`,
  its own system prompt, and `--json-schema` for the answer (`LiveAnswer.schema`, fixed text that
  lists `say` first, the field that streams in as the reply). Started plainly, the process
  registered itself as a session in Vignette's inbox and could read files, so those flags are the
  isolation.
- The process stops before any screen content is sent unless its `init` line lists no tool but
  `StructuredOutput` and no MCP server. An `init` line that never comes before the warm-up's result,
  or has no list of tools, stops it too, since it proves nothing. Its warm-up ask checks that line and
  caches the prompt. The check needs an ask: `claude` prints its `init` line only once a message arrives, and its answer to an `initialize` control request lists no tools (measured on Claude Code 2.1.358).
- It runs on Claude's 5-minute prompt cache (`CLAUDE_CODE_PROMPT_CACHE_TTL=5m`). An ask after the
  cache ends would write the whole conversation again, so the process stops 4.5 minutes after its
  last request (`LiveResponder.idleLimit`). It also stops when the screen is cleared or live ink is
  turned off, and starts a new conversation after 12 asks.
- Esc stops one turn and keeps the conversation. `interrupt()` writes a `control_request` with
  `subtype` `interrupt`, which ends the turn within milliseconds and keeps the process. The turn then ends with a `result` that has `is_error` true and `subtype`
  `error_during_execution`, which is not an answer or a failure. Its deltas and its result are
  dropped, and nothing new is sent until the result arrives. The process stops if that takes more
  than 3 s. The warm-up is never interrupted.
- In a test launch it runs only the `claude` that `VIGNETTE_CLAUDE` names, since any other runs on
  the person's account. `scripts/e2e/fake_claude.py` stands in for it.

## Codex's

- `CodexDriver` runs one `codex app-server` on a Codex home of Vignette's own,
  `live-ink/codex-home` under Application Support, and never on the person's. Codex sends its
  home's `AGENTS.md` to the model on every turn, whatever its config says.
- The server takes every switch in `CodexIsolation.arguments`, which turn off its features, and a
  model catalog from `codex debug models` with the fields that add tools taken out
  (`CodexIsolation.strippedCatalog`). An unknown feature name stops the server at once, and the
  responder reports it. `-c mcp_servers={}` merges with the configured servers rather than replacing
  them; `-c mcp_servers.<name>.enabled=false` turns one off.
- After `initialize`, `account/read` must name an account. An error from it ends the start with its
  own message, so it says Codex isn't signed in only when that message is about signing in
  (`CodexDriver.accountProblem`). Then `model/list` picks the model:
  `gpt-6-astra` when it is offered, else the account's default, at `low` effort.
- The warm-up is the isolation check. Its thread's model provider is `vignette_check`, a listener
  on localhost inside Vignette (`CodexCheckProvider`). The real thread opens only when the request
  that listener receives carries no tools and nothing in its input but Vignette's prompt and the
  warm-up (`CodexIsolation.refusal`). The real thread is `ephemeral`, with the system prompt as
  its base instructions, and gets a warm-up of its own, unless an ask is waiting by then. That ask
  is then the thread's first turn, and when it fails, not interrupted, the start fails as a failed
  warm-up does: the process stops and Codex shows why (`ResponderEvent.firstTurnFailed`).
- A refused check is not run again until Vignette restarts or the `codex` at that path is another
  file, by its size or modification date (`BinaryStamp`). Until then an ask to Codex is answered at once with the refusal, and starts nothing:
  `[live-ink] responder codex not started: the isolation check refused this codex`.
- Esc sends `turn/interrupt`. The idle stop, the conversation's 12 asks and the interrupt's 3 s are
  the same as Claude Code's.
- In a test launch it runs only the `codex` that `VIGNETTE_CODEX` names.
  `scripts/e2e/fake_codex.py` stands in for it.

## Codex's sign-in

- Vignette's Codex home is signed in once, through Codex's browser login (`CodexLogin`).
- The sign-in is a row in the Live Ink tab while Codex is installed, and one on setup's
  permissions page (`docs/live-ink-setup.md`). Setup's row has no Sign Out (`CodexSignInRow`).
- A test launch (`VIGNETTE_SETTINGS`) that leaves the home folder in place has no Codex home, so it
  offers no Codex and cannot sign in or out (`CodexSignIn.defaultHome`): it runs no agent tool on the
  person's own home. `CFFIXED_USER_HOME` moves the home, as the end-to-end runner does.
- A sign-in or a sign-out sets Codex's availability in `ResponderStatus` and tells `LiveResponders`
  (`onCodexSignIn`), which restarts Codex's responder (`LiveResponder.restart(whenIdle:)`), so
  neither the old sign-in nor a failure from before holds. At a sign-in, a start or a turn under way
  is left to finish, and an ask waiting then goes to the new process. A sign-out first stops the
  process and fails its asks (`onCodexSigningOut`). The new
  conversation has seen no picture, so its first ask sends one. An isolation check's refusal holds
  across it, since it is about the codex file, not the sign-in.

## How long a reply is

- A schema cannot count sentences, so Vignette keeps the first three of a responder's reply, or
  one for each new pin when there are more (`LiveAnswer.sentences(forPins:)`,
  `LiveAnswerReply.swift`), split as Foundation splits sentences. The cut
  applies as the reply streams in and once the answer is whole, so a streamed reply stops growing
  where the answer will end. A session's reply keeps every sentence.

## In `[state]`

- `liveInk.noteTarget` is `responder claude`, `responder codex` or `session`, or null with no note.
- `liveInk.responders` has `conversing`, the agent the last ask went to, and for each agent its
  process's `state`, `conversation`, `answered`, `waiting`, the `reason` it failed, and its
  check's `availability`.
