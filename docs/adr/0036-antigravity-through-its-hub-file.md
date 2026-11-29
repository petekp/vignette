# Antigravity through its hub file

Status: accepted, 2026-11-28. Pete chose to build Send to Antigravity ("Build step 1") and its
mark in the session menu, the full-colour arch ("let's do the makers marks. full color").

Antigravity, Google's agent app, keeps its conversations in a language server it starts. Vignette
sends to one of them the way it sends to a Codex thread: the session menu lists them, and Send,
Reply and a pin comment reach the one chosen. Google documents the server's
`ConversationService` for Antigravity's own agents, in the skill the app ships at
`~/.gemini/antigravity/builtin/skills/conversations/SKILL.md`. It does not document how an app
outside Antigravity finds the server.

## What happens

The language server writes `~/.gemini/antigravity/daemon/hub_<port>.json` with its process id,
its HTTP port and a CSRF token. `AntigravityServer` reads that file, skips one whose process is
gone, and calls the service on the loopback with the token. A listing is `ListConversations`. A
send checks the conversation with `GetConversation`, then runs the app's `agentapi send-message`
with the port and the token in its environment. The token is never logged or shown. The title it
passes, "From the user, through Vignette", shows to the person in Antigravity's window. The agent
is told the system sent the message, so the line itself starts "From the user:", as every line
Vignette sends does.

The file's name, folder and keys are Google's to change, and so is the service's route. If they
change, Vignette finds no server, or the server answers 404 without `not_found`. While Antigravity
runs, a send then fails on its card with "Vignette can't reach Antigravity. An update to
Antigravity may have changed how." When the file has other keys, the log names them, never their
values.
The session menu lists no Antigravity conversations, which is what it shows when the app is closed.
Claude Code and Codex are unaffected.

The vignette skill goes into Antigravity with `agy plugin install`, and its agent pushes cards
with `agent=antigravity&session=$ANTIGRAVITY_CONVERSATION_ID`. `docs/rules/send.md` and
`docs/rules/agent-plugin.md` have the rules.

## What was weighed

- Waiting for a documented way in. None is announced. The hub file is what Antigravity's own
  `agentapi` is given when the app starts a tool, so Vignette reads what Google's own tools use.
- Running `agentapi` for everything. It sends but does not list, and it exits 0 for an id no
  conversation has, so the listing and the check before a send need the service anyway.
- Sending with the service alone. It has no method that sends a message into a conversation.
- Gemini CLI. It has no way in from outside its terminal, so it is left out.
- Bringing Antigravity forward after a send, or a "conversation you came from" target. Send never
  brings an app forward without a rule for it (`scripts/check-app-activation.py`), and Antigravity
  has no pane to focus.
