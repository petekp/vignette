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
| Where the note's target starts (`docs/live-ink-sessions.md`) | `DestinationChoice+LiveNote.swift`, `LiveInk+NoteStart.swift`, `LivePageServer.swift` |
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
- A press on the screen can start a responder before the note opens (`LiveInk.prepareResponder`).
  When a responder still needs to start, the press can list sessions once per chord hold.
  The first complete list guides preparation. The note uses the same choice rule
  (`DestinationChoice.noteTarget`) and receives later answers from that listing
  (`LiveInkHoldListing`). A fresh answer can still select a session after preparation starts.

## Claude Code's

- `ClaudeDriver` runs one `claude -p` process in stream-json mode, with `--safe-mode --tools ""`,
  its own system prompt, and `--json-schema` for the answer (`LiveAnswer.schema`, fixed text that
  lists `say` first, the field that streams in as the reply). Started plainly, the process
  registered itself as a session in Vignette's inbox and could read files, so those flags are the
  isolation.
- The process stops before any screen content is sent unless its `init` line lists no tool but
  `StructuredOutput` and no MCP server. An `init` line that never comes before the warm-up's result,
  or lists no tools at all, stops it too, since it proves nothing. Its warm-up ask ($0.001 to $0.01) checks that line and
  caches the prompt. The check needs an ask: `claude` prints its `init` line only once a message arrives, and its answer to an `initialize` control request lists no tools (measured on Claude Code 2.1.358). An ask costs about 1 to 4 cents at API prices (measured 2026-10-06). Most of that
  is a new screen being written into the prompt cache, so a follow-up that sends no picture costs less.
- It runs on Claude's 5-minute prompt cache (`CLAUDE_CODE_PROMPT_CACHE_TTL=5m`). An ask after the
  cache ends would write the whole conversation again, so the process stops 4.5 minutes after its
  last request (`LiveResponder.idleLimit`). It also stops when the screen is cleared or live ink is
  turned off, and starts a new conversation after 12 asks.
- Esc stops one turn and keeps the conversation. `interrupt()` writes a `control_request` with
  `subtype` `interrupt`, which ends the turn within milliseconds and keeps the process (measured on
  Claude Code 2.1.302). The turn then ends with a `result` that has `is_error` true and `subtype`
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
  responder reports it.
- After `initialize`, `account/read` must name an account. An error from it ends the start with its
  own message, so it says Codex isn't signed in only when that message is about signing in
  (`CodexDriver.accountProblem`). Then `model/list` picks the model:
  `gpt-6-astra` when it is offered, else the account's default, at `low` effort.
- The warm-up is the isolation check. Its thread's model provider is `vignette_check`, a listener
  on localhost inside Vignette (`CodexCheckProvider`). The real thread opens only when the request
  that listener receives has `tools: []` and nothing in its input but Vignette's prompt and the
  warm-up (`CodexIsolation.refusal`). The real thread is `ephemeral`, with the system prompt as
  its base instructions, and gets a warm-up of its own, unless an ask is waiting by then. That ask
  is then the thread's first turn, and when it fails, not interrupted, the start fails as a failed
  warm-up does: the process stops and Codex shows why (`ResponderEvent.firstTurnFailed`).
- A refused check is not run again until Vignette restarts or the `codex` at that path is another
  file, by its size or modification date (`BinaryStamp`). The check's answer holds for
  one file. Until then an ask to Codex is answered at once with the refusal, and starts nothing:
  `[live-ink] responder codex not started: the isolation check refused this codex`.
- Each ask is one `turn/start` with the pictures as `data:` URLs and the strict answer schema
  (`LiveAnswer.strictSchema`). The answer streams in as `item/agentMessage/delta`.
- Esc sends `turn/interrupt`. The idle stop, the conversation's 12 asks and the interrupt's 3 s are
  the same as Claude Code's.
- In a test launch it runs only the `codex` that `VIGNETTE_CODEX` names.
  `scripts/e2e/fake_codex.py` stands in for it. Its `app-server` answers `account/read` as signed in
  when its home has an `auth.json`, and its isolation check posts a request to the provider as
  Codex does.

## Codex's sign-in

- Vignette's Codex home is signed in once, through Codex's browser login. `CodexLogin` starts a
  `codex app-server` in that home, asks `account/login/start` with type `chatgpt`, and opens the
  page it answers. The sign-in ends when the server reports `account/login/completed`, after 10
  minutes, or when it is cancelled. Stopping the server ends the login and frees its port.
- Codex serves the login's callback on `127.0.0.1:1455`. When something holds that port, Codex
  sends it a `GET /cancel`, which would end another Codex login waiting there. So `CodexLogin` does
  not start while 1455 is taken, and says why.
- Codex keeps the sign-in in `auth.json` in that home and renews it there. Vignette pins the file
  store (`CodexSignIn.arguments`), so `CodexSignIn.isSignedIn` can tell whether the home is signed
  in from the file, without starting Codex. Only whether the refresh token is there is read.
- The sign-in is a row in the Live Ink tab while Codex is installed, and on setup's
  permissions page for live ink, after Use Live Ink, while Codex is installed and Claude Code can't
  answer (`CodexSignInRow`). Without
  setup's row, a person with Codex alone would finish setup with no agent that can answer. Setup's
  row has no Sign Out.
- A test launch (`VIGNETTE_SETTINGS`) that leaves the home folder in place has no Codex home, so it
  offers no Codex and cannot sign in or out (`CodexSignIn.defaultHome`): it runs no agent tool on the
  person's own home. `CFFIXED_USER_HOME` moves the home, as the end-to-end runner does.
- Sign Out runs Codex's own `account/logout` in that home. It asks OpenAI to revoke the tokens,
  waiting up to 10 s, then deletes the sign-in. `CodexLogin.signOut` gives Codex 15 s, then removes
  `auth.json` itself if it is still there, since the folder is Vignette's.
- A sign-in or a sign-out sets Codex's availability in `ResponderStatus` and tells `LiveResponders`
  (`onCodexSignIn`), which restarts Codex's responder (`LiveResponder.restart(whenIdle:)`), so
  neither the old sign-in nor a failure from before holds. A start or a turn under way is left to
  finish, and the restart follows it; an ask waiting then goes to the new process. The new
  conversation has seen no picture, so its first ask sends one. An isolation check's refusal holds
  across it, since it is about the codex file, not the sign-in.

## How long a reply is

- Both responders get the same system prompt (`LiveResponderPrompt.swift`). It asks for two short
  sentences in `say`, never more than three, and the likeliest cause rather than a list of possible
  ones. In 11 runs on 2026-11-15, under the earlier wording of one to three sentences, Claude wrote up
  to six.
- A schema cannot count sentences, so Vignette keeps the first three of a responder's reply
  (`LiveAnswer.maxSentences`, `LiveAnswerReply.swift`), split as Foundation splits sentences. The cut
  applies as the reply streams in and once the answer is whole, so a streamed reply stops growing
  where the answer will end. A session's reply keeps every sentence.
- A focus tour has at most three stops, one for each sentence a reply keeps.
- The prompt tells the responder never to state a size, distance or pixel count it read off the
  picture, since the picture is scaled. In those 11 runs, every answer that gave the gap above a
  field said 30 or 32 px, where the page had 18 pt. A number the window's text shows is fine.

## In `[state]`

- `liveInk.noteTarget` is `responder claude`, `responder codex` or `session`, or null with no note.
- `liveInk.responders` has `conversing`, the agent the last ask went to, and for each agent its
  process's `state`, `conversation`, `answered`, `waiting`, the `reason` it failed, and its
  check's `availability`.
- `[live-ink] responder ready|notInstalled|signedOut agent=<client>` logs each check's answer.
