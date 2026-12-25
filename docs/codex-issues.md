# Codex issues

This file tracks the open problems between Vignette and Codex, the CLI and the Codex desktop app
(`/Applications/ChatGPT.app`, bundle id `com.openai.codex`). Each issue says what happens and
what would fix it.

The end-to-end tests fake
Codex with `scripts/e2e/fake_codex.py`. A fix is verified against the real CLI and the real app,
and gets an end-to-end scenario wherever the fake can show it.

## How Codex works, as of CLI 0.159.2 and app 26.928

Each fact here was read in the Codex source at tag `rust-v0.159.2` or checked
on this Mac on 2026-10-01.

- **The app's engine is private.** The Codex app runs `codex app-server` as a child process over
  standard input and output. It listens on no socket and no port, so nothing outside the app can
  ask it anything.
- **`codex queue` writes to a shared queue, not to an engine.** It sends `thread/queue/add` to a
  server of its own, which stores the message in `~/.codex/queue_1.sqlite`. Every engine checks that
  queue every 10 s and when it loads a thread, and starts a turn for any thread it has loaded and
  that is idle. It starts nothing while the thread's last turn is a stopped one: the line waits until the person's next message has run (0.169). A thread no engine has loaded keeps its message until someone opens it. Codex's
  maintainers call that intended (openai/codex#44491). The command prints the same line and exits
  0 either way.
- **An engine locks each thread it has loaded.** It holds an exclusive `flock` on
  `~/.codex/thread-writer-locks/<thread id>.lock` while it has the thread and deletes the file when it
  lets go (`codex-rs/rollout/src/writer_lock.rs`).
- **Nothing in the protocol says which thread a window shows.** The app-server protocol has no
  focus or visible-thread concept, and no notification for the app moving between threads.
  The app's own IPC socket carries whole conversations to its clients, so Vignette leaves it alone.
- **The app's accessibility tree is empty.** Since it left Electron the app shows one window with
  12 empty groups, and refuses `AXManualAccessibility` and `AXEnhancedUserInterface`. VoiceOver does
  not change that. The issue is openai/codex#25740.
- **The app's log names each page its window moves to.** The main process logs
  `received browser sidebar owner sync … ownerRoutePath=<route>` on every page change, in
  `~/Library/Logs/com.openai.codex/<year>/<month>/<day>/codex-desktop-<run>-<pid>-<part>.log`, with
  the day in UTC. A Codex thread on this Mac is `/local/<id>`. Other routes are the home page (`/`),
  a new thread not sent yet (`/local/client-new-thread:<id>`), a ChatGPT chat (`/c/<id>`) and a
  "dot" page (`/dots/<id>`), whose id the thread store does not have. The line is marked sensitive in
  the app's code, so a build could strip it.
- **`thread/read` finds a thread by id whatever its age.** It answers for a thread no engine has
  loaded, with `status: notLoaded`, and refuses an id the store does not have.
- **`thread/list` leaves out `codex exec` threads.** With no `sourceKinds` it returns only the
  interactive ones (`cli` and `vscode`). Vignette sends none, since nobody sends a drawing to an
  `exec` run.

## Issues

### C10: A line Codex just took may read as removed in Codex

**What happens, unverified.** A look finds a line gone from the queue, then searches the thread's
rollout for the request's id. Found means taken; not found means the person removed it in Codex, and
the request and the card's Sent record are cleared. If the engine takes the line from the queue
before it writes the user message to the rollout, a look in between reads a taken line as removed.
Nobody has checked the order in Codex's source or seen it happen.

**A possible fix.** Call a line removed only when two looks in a row find it gone and not in the
rollout. The cost is one more look, 3 s or more, before a line deleted in Codex is cleared.

### X2: The in-app browser agent's right-click opens a menu over the app in front and takes its keys

**What happens.** When an agent's script right-clicks in Codex's in-app browser
(`click({button:'right'})`) while the Codex app is behind another app, a native menu window opens
over the app the person is using. It takes that app's keyboard without bringing Codex forward.
WindowServer logs the theft as a key thief. Keys typed in the meantime go to Codex. The window stays
until the person clicks it away or switches apps. Seen in Codex app
26.1111.21308 on macOS 27.2.1.

To find a theft, search WindowServer's unified log, which keeps these lines for a few days:
`log show --start <time> --end <time> --predicate 'process == "WindowServer" AND (eventMessage CONTAINS "StealKeyFocus" OR eventMessage CONTAINS "keyThief")'`.
The `key thief updated <connection id> … (<name>)` lines name the app that took the keys. Keep the
time range short: a search of three hours took over five minutes.

**Proposal, not reported.** Codex's browser agent should not open the app's native context menu on
a scripted right-click, or should not open it while the app is behind another app. Until then, an
agent can open a page's right-click feature by dispatching a `contextmenu` event in the page.
Whether that avoids the native menu is unverified. Filing the report needs Pete's yes.
