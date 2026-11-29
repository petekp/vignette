# Sending to Antigravity

How Send reaches a conversation in Google's Antigravity app. `send.md` has what Send does for every
agent, and ADR 0036 why Vignette depends on Antigravity's hub file.

- An Antigravity conversation is addressed by its id (`AntigravityConnection`). `AntigravityServer`
  is the one thing that reads Antigravity's hub file, `~/.gemini/antigravity/daemon/hub_<port>.json`,
  and speaks to the app's language server. A hub file whose `pid` is not running is left from an
  earlier run and skipped.
- The server serves `product.v1.ConversationService` over Connect HTTP+JSON on the loopback, with
  the file's `csrfToken` in an `x-antigravity-csrf-token` header. A listing is `ListConversations`,
  the 20 conversations changed last, and a `GetConversation` of each one asked for by its id. An
  archived conversation and one an agent started (one with a `parentConversationId`) are left out.
- The server can be slow: `ListConversations` took 0.8 to 3.6 s in 33 reads, and once Send's
  call got no answer in the 5 s it waits (2026-11-29).
- A listing the server does not answer, or answers with a server error, gives the conversations it
  last listed, plus any asked for by id that it answered before, with no run state. It makes no
  further call. A read by id that fails the same way gives what was last read. Any other refusal, or
  an answer that is no list, gives none. With no running Antigravity, what was kept is dropped. A
  conversation archived since can still be listed, and the send's check refuses it. Conversations
  are kept in memory, so a first listing that fails after Vignette launches gives none. The log says
  `[antigravity] list failed: <why>; kept <n>`.
- A conversation is named by its title, else the summary its agent wrote, as the app names it, and
  placed by its project's first folder (`~/.gemini/config/projects/<id>.json`).
- The service has no method that sends, so a send runs the app's `agentapi send-message
  --title="From the user, through Vignette" <id> <line>` with `ANTIGRAVITY_LS_ADDRESS` and
  `ANTIGRAVITY_CSRF_TOKEN` in its environment. `agentapi` takes an id no conversation has and exits
  0, so every send first checks the conversation with `GetConversation` (`AddressGuard.preflight`).
  The person sees the title in Antigravity's window. Its agent reads the line as a message from
  `system`, without the title (measured 2026-11-28), so the line's own "From the user:" is what
  tells it who sent it (`send.md`).
  An idle conversation starts a turn on the line, and a running one takes it when its turn ends.
- Nothing holds a line while the app is closed: the send fails and says so. A hub file left by a
  closed app, even one that does not parse, reads as the app not running.
- With no hub file while the app runs, one whose keys changed, or a check refused with anything but
  a 404 `not_found` or a server error, the card says Vignette can't reach Antigravity. A 404 without
  `not_found` is a route the server does not serve, which is how a renamed service answers. When
  the file has other keys, the log names them, never their values.
- A check the server does not answer, or answers with a server error, says Antigravity didn't
  answer, and the person can send again.
- Vignette never starts, opens or stops an Antigravity conversation, and Send never brings the app
  forward. No running Antigravity means no Antigravity destinations, which is not an error.
