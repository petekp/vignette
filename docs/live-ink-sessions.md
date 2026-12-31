# Live ink: notes sent to a session

A note sent to an agent session: its card, its turn, the session's answer and the result card. The rest of live ink's rules, and which file owns which part, are in `docs/live-ink.md`.

- A note sent to a session leaves the window as a card (ADR 0023). Send gets one line that names the app, the window and its URL and gives each pin's number and words, with a picture of
  the window with the pins drawn in. The card is the
  window without the pins, written to the watch folder as `Live ink note <date> at <time>.png`
  (`LiveNoteCards.send`), with the person's pins as its drawing, each holding its words as its comment
  (`LiveInk.noteCard`; without a pin, `LivePacket.drawingNote`), so it opens, copies and sends again like any drawn-on screenshot.
  Copy to Clipboard and Instant Draw leave it alone, as they leave an `add`, and the card shows the
  send as a send from the editor does. As soon as that file and its drawing are on disk, the card slides into the corner
  as a new screenshot's card does, with the drawing on it from its first frame
  (`ThumbnailController.show(_:drawing:)`), and the pins fly from the window to its corner
  (`docs/live-ink-sent-pins.md`). The card itself does not fly from
  the window: a flight from a whole window moves most of the screen at once, which disorients.
  A note with no pin, or with one its picture does not show, gets its card once its request is stored.
  A send that cannot be stored takes the card and its file back, and the pins fly back or stay, with the reason beside them.
- Each note's turn is read twice a second, once per session per tick (`LiveNoteCards`), off the main
  thread. A Claude Code session's comes from the `turn` file the plugin's hooks write in the inbox it
  was listed from (`ClaudeCodeConnection.turn(of:)`, `AgentDestination.inbox`), only while that inbox
  is live and holds that session. Claude Code's own status cannot stand in for that file: with the plugin's monitor running,
  `claude agents --json` reported `busy` for a session that was idle. A Codex thread's comes from its rollout, the file its engine
  appends each turn's start and end to (`CodexTurns`), read from its size just before the send,
  until the line shows as a user message and its turn ends. `thread/read` names the file again when
  it stops growing for 30 s. A rollout shape `RolloutTurns` does not know reads as no turn
  (`[live-ink] codex rollout … unreadable`). A tick due while the last one's reads run is skipped,
  and each tick's readings reach the waits as one input. Clearing the screen or placing new pins
  leaves it running. Vignette stops waiting 3 minutes after the session takes the request when it
  sees no turn start, 30 minutes into a turn it saw start, or 30 minutes after the ask while the
  request is still queued (`TurnWatch`). `[state] liveInk.watching` counts the notes watched.
- While a watched note's session waits on the person in its own app, its note card says "Waiting
  for you" and offers Show session (`vignette://show-session`, `SessionShowing`). When the session
  goes on, or the wait ends, the card goes back to what it showed before. A Claude Code session waits
  when the plugin's Notification hook hears a permission prompt or a question that went about 6 s
  with no typing. The hook writes an `asking` file beside `turn`, and the next tool call's end, the
  next prompt or the turn's end removes it (`turn.sh`). A Codex thread waits while its turn has a
  `request_user_input` call with no output in the rollout (`RolloutTurns`). Codex's command
  approvals leave no line there, and Antigravity reports no such state, so neither shows it. The
  card comes up when it is not on screen, as a send's notice does. One
  pure value, `NoteCardGroups`, holds every wait and groups the notes that end in one reading on one
  window. `NoteCardWait` decides each note, in any order of its reply, its turn's end and its
  delivery.
- When a turn ends before its work is done, the note card says so instead of Done, offers Show session,
  and Vignette does not look at the window again. A Claude Code turn an API error ended leaves a
  `failed` file beside `turn` (the plugin's StopFailure hook, `turn.sh`), and one the person stopped
  ends its transcript with Claude Code's interrupt marker. A Codex turn that was stopped ends in the
  rollout with `turn_aborted`, and one an error ended with a `task_complete` that has an `error`. A
  plugin from before the `failed` file reads as a turn that finished. Antigravity reports neither.
- A session's answer with `scripts/reply --answer`, words and marks (`LiveAnswer`, in the reply's
  bundle), becomes the note's result card
  (`LiveNoteCards.answer`): the window captured afresh, since the session has usually changed what it
  shows, with each mark at the words it names in that capture (`ResultCard.marks`). The card is from the session: `LiveNoteCards` records the
  agent and the session on it as an `add` does, so it wears the agent's tab and Reply on it goes
  back there (`Agent.origin`). The reply's stage is then `shown`, with no file of its own. A
  window off the screen, or a relaunch since the note went, makes the reply a card on the picture
  the session was sent, with a ring or an arrow for each mark that gave a box (`Reply.cardMarks`),
  laid out the same way on that picture (`ScreenshotRequests.Callbacks.cardCanvas`).
- A card live ink makes draws its marks at full size, however small the window
  (`UITweaks.liveInkMarkScaleRule`). A screenshot's marks shrink when it is smaller than the screen. A live ink card shows the window as live ink marked it, at
  the screen's own size. Its marks are laid out in the capture's points at the capture's scale
  (`ResultCard`, `cardCanvas`), so the layout and the drawing must use the same point scale. A note
  card's drawing is made at mark scale 1 (`LiveNoteCards.send`). A result card's and a reply card's
  are made by the rule. An agent's note on any card keeps the floor every agent's note has: a model
  that resizes the card reads its text at no less than `ui.smallestNoteText` px.
- When a session's turn ends with no reply, Vignette looks at the window again, unless it is Herdr's, and may make a
  result card: `docs/live-ink-result-cards.md` has the rule.

## Where a note's target starts

A new note's target starts on the first of these that applies (`DestinationChoice+LiveNote.swift`,
ADR 0037). The note logs which one, once, when it is sent or first picked by hand:
`[live-ink] note target session reason=page`.

1. The target picked by hand on this note (`hand`). A cached list cannot rule out that session.
   If every client has answered afresh and the session is still missing, the note falls back to the responder.
2. Herdr's focus (`herdr`), only when that pin is on the Herdr app's own window: the session in its
   focused pane, else the one session in its focused tab, as Send reads it. Only Claude Code
   sessions are read there (`DestinationChoice.markedByHerdr`). It is skipped while the note before,
   on Herdr's window too, went to another target and the same session is still in front
   (`NoteFacts.passedOver`), so a pick over it holds until another pane has the focus. It is also
   skipped while a responder's conversation is on the screen. Until Claude Code has answered, the
   note waits on the responder.
3. A target the person chose lately. That is the session or responder the note before was sent to
   (`note-before`), or Send's kept pick (`kept`): the session picked by hand in Send's menu and sent
   to in the last 10 minutes (`DestinationChoice.KeptPick`). When both apply, the newer one wins.
   While the newer one's session may still be listed, the note waits for it on the responder.
   The note before's session follows a `/clear` to the session that took its place. A Reply or an
   answer button in a responder's conversation counts as a note sent to that responder, at the
   time of that turn (`LiveInk.respond`). A responder
   counts here only until the screen is cleared (`LiveResponders.conversing`), so a conversation still
   never moves to the other agent by itself.
4. The session building the page the field's pin is on (`page`). The window's URL must be an `http` or
   `https` page at `localhost`, `127.0.0.1` or `[::1]` that names a port. Vignette finds the
   process listening on that port and the folder it works in (`LivePageServer`, with libproc,
   off the main thread, from the glance the note reads as it opens). The note starts on the one
   running session working in the same checkout, from any subfolder: the checkout's own top-level
   folder is the same (`SessionPlaces.Found.checkoutFolder`). Two Codex worktrees of one
   repository, or two worktrees whose folders have the same name, are different checkouts. With
   two such sessions, or none, or a server in Docker or outside a repository, this rule does not
   apply.
5. The responder (`responder`), or with none able to answer the first running session (`newest`),
   as `docs/live-ink-responders.md` says.

The menu can show cached sessions immediately. An exact match for the newest choice applies at once.
While that choice is missing, the note waits on the responder until every client has answered
afresh. A replacement after `/clear` and rule 4 also wait for fresh answers, since another session
could match. Herdr's focus is always read afresh and names one session, so it applies at once. The
note can therefore open on the responder and move to the page's session a moment later, before the
person picks. The kept pick and the note before's session are asked for by id
(`SessionListing.readByID`), since Codex and Antigravity list only the sessions used last.