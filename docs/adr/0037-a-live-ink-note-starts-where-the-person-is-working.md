# A live ink note starts where the person is working

Status: accepted, 2026-12-12. Changed 2026-12-30: on Herdr's own window, rule 4 comes before rule 2,
because comments about one tab's session went to the session of the comment before. A session the
person picks over the one in front still holds while that one stays in front. Pete asked for it ("with live ink, we should implement more nuanced
logic around what session we show my default in the popover session menu. right not it always
defaults to claude") and chose the order below.

A live ink note's target menu used to start on the session the note before went to, else on a
responder. A note on a page Pete was building therefore started on Claude, the responder, even
while the session building that page was running. A note now starts on the first of these:

1. A target picked by hand on this note.
2. The more recent of the note before's target and Send's kept pick.
3. The one running session working in the checkout that serves the page, when the window shows a
   page from `localhost`, `127.0.0.1` or `[::1]` on a port.
4. Herdr's focused pane's session, when the ink is on Herdr's own window.
5. The responder, as ADR 0026 says.

`docs/live-ink-sessions.md` holds the rule as it stands.

## What it changes in ADR 0026

ADR 0026 says a note starts on the agent the person used last among those that can answer, and on
the agent the last ask went to until the ink is cleared. That still holds when no session applies.
It no longer holds when the kept pick, the page's checkout or Herdr's focus names a session: the
note then starts on that session, not on a responder. A responder the note before went to still
comes before a guessed session while its conversation is on the screen, so a conversation never
moves away by itself. A kept pick newer than that conversation's last turn does take the target. A
Reply or an answer button starts a turn, as a note does.

## Why this order

A choice the person made comes before a guess. The note before's target and the kept pick are both
choices, so the newer wins. The page's checkout and Herdr's focus are guesses: a page's server
names a folder, not a session, and Herdr keeps its focused pane while its window is behind another.
The page comes before Herdr because it says what the ink is about. Herdr's focus says only which
terminal was used last.

## Considered

- Matching the page's checkout by repository alone. Two worktrees of one repository often run at
  once, each with its own session and server, so it would pick the wrong one. The match needs the
  same worktree.
- Picking a session when two run in the page's checkout, such as the one used last. That is a
  guess between sessions the person can tell apart and Vignette cannot, so neither is picked.
- Finding the port's process with `lsof`. It starts a process for each note, and on the M4 Max it
  took 110 ms where libproc's calls took 5 ms over every process.
- Herdr's focus for any agent. Vignette finds a pane's session from the Claude Code plugin's inbox
  or the inbox mod's `inbox.session` label, which name Claude Code sessions. Whether Herdr can
  name a Codex pane's thread was not checked, so the note keeps Send's Claude Code limit
  (`DestinationChoice.markedByHerdr`).
