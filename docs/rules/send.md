# Send

- A comment on a shared pin, or one that tags the agent, reaches a session without Send, through the
  same connections, with its own line and store (`docs/rules/live-comments.md`).
- A listing answers in parts: a kept list at once, then each client's fresh list
  (`SessionListing.list`). Every menu that lists sessions, the editor's target menu and live ink's
  note, passes each answer through one rule (`DestinationChoice.replacesList`): an answer that is
  not complete never replaces a complete list, since it lacks every session of a client still to
  answer. The complete list stays, even when it is older, and on a swap the image before's, until
  the next complete answer. A new menu of sessions uses the same rule.
- Every line an agent session gets, Send's, Reply's and a pin comment's, starts "From the user:",
  then the person's words, then Vignette's note in brackets (`ScreenshotRequests.userLine`). The
  line says who it is from itself, since Antigravity's agent is told the system sent it. "From
  Vignette:" stays in the note, because the skill loads on it.
- Send never brings the destination's app forward. The card says what happened, and the person
  decides where to look. When they sent from the destination's app, the hand-back returns them
  there (`FocusReturn`, `docs/rules/stack.md`). Only the person brings it forward, with Show session
  on a live ink note card whose session waits for them (`SessionShowing`).
  `scripts/check-app-activation.py` fails a call that activates, launches or opens an app outside
  its allowed list.
- A destination is an agent session, never the terminal displaying it. Codex is addressed by its
  thread UUID and nothing else: `codex queue --thread` resolves the UUID in the thread store or
  fails, which is `AddressGuard.runtimeEnforced`, and stores the message in Codex's queue. An
  Antigravity conversation is addressed by its id (`AntigravityConnection`). Its server can be slow:
  a listing has taken 3.6 s, and a send's 5 s wait for it has run out. So a listing it does not
  answer gives the conversations it last listed. Claude Code is addressed by its session id,
  through the plugin's inboxes (`ClaudeCodeConnection`): one folder per Claude Code process,
  `claude-sessions/<pid>/` under Application Support, holding the session it runs now, its folder
  and a file its monitor touches every 3 s. Only a session whose process and monitor are both alive
  is listed, since only those can receive, in any terminal. `/clear` and
  `/resume` give the same process another session, so Vignette checks that the inbox still holds
  that exact session immediately before writing the line (`AddressGuard.preflight`). A session in no
  inbox is an error, "closed" or "cleared", and never another session. The line is accepted once it
  is in the inbox; the session reads it when its turn ends. The image travels as a path the session
  opens itself, so a Claude Code session that may not read it stops on a permission prompt, which
  Vignette cannot see. So turning Claude Code on, in setup or the Agents tab, also adds
  `ClaudeReadRule`, one `Read(…/requests/*/image.png)` rule in `~/.claude/settings.json`'s
  `permissions.allow`, which lets Claude Code open the sent images without asking, and turning it
  off there removes the rule. While the plugin is in, the Agents tab has a switch for the rule
  alone. A launch never adds it. Nothing checks the session again when `inbox.sh` prints a
  waiting line, so a line still waiting at a `/clear` or `/resume` goes to the new session.
- A project with past Claude Code sessions and none running offers Continue last session and New
  session in both session menus (`StartableSessions`, `SessionStart`). Search finds them, after the
  running sessions; the top rows, the project submenus and their counts hold running sessions only,
  unless none is running, when these rows fill the top rows (`SessionMenu.menu`). Sending to one opens a tab in
  the space the Herdr window shows (`HerdrLauncher`, through `hc run`), starts `claude --resume <id>` or `claude --session-id <id>` there, waits up to
  45 s for its inbox, then writes the line as any send does. An `hc run` that gives no answer in
  time may still have opened the tab, so its inbox is waited for the same way. Only a person's pick starts a process:
  the rows travel apart from the running sessions (`Candidates.startable`), so `DestinationChoice`
  never picks them, and only the menus join the two (`DestinationChoice.Answer.sessions`). Without the Herdr app and `hc` no row is offered. The line is not passed as `claude`'s first prompt: that would put the person's message in the shell's command line, and "sent" would no longer mean the line is in the session's inbox. A shell function named `claude` runs in the tab but an alias does not, since a shell does not expand an alias in `"$@"` (`HerdrLauncher.wrapped`).
- Send never reuses Done. It renders the drawing on `RenderingQueue` and closes nothing while it
  waits. The request is stored before the image leaves the editor, so a failure anywhere before then
  leaves the drawing where the hand left it. A rendering belongs to the opening Send was
  pressed in (`annotator.opening`). One that answers after that opening ended is dropped, even when
  the same image is open again, and nothing is sent or closed
  (`[send] dropped <name>; the editor moved on`). A list of agent sessions that
  arrives after its opening ended is dropped as well, including a close and reopen of the same
  image. Both discovery continuations compare `annotator.opening`. A rendering that fails is a
  refusal, never a send of the bare screenshot: only an empty drawing sends the picture
  itself, and it goes through PNG whatever the capture's own format is. Reply to the card's own
  agent session, with the drawing exactly as the agent sent it (`Agent.hasSentDrawing`), sends the
  person's words and no picture (`ScreenshotRequests.Picture.unchanged`). A PNG card needs no
  rendering, and its file is cloned as the request's `image.png`. With no words and no option
  picked there is nothing new to send: the bar's Reply is unavailable, and Return and Cmd+Return copy and close as
  Done does, with no error (`docs/rules/annotator-toolbar.md`). An undo back to the agent's drawing
  counts as unchanged. An edit to the picture in another app, a new text style or mark scale, and a
  card path with a line break in it count as changed, so the picture goes
  (`ScreenshotRequests.Carried`). A file with no
  recorded drawing always sends the picture. Send closes the editor
  without a Copied notice, and the queue carries on to the next card: a list of files to annotate is
  something the person asked for, and handing one of them to an agent does not withdraw the rest.
  Once the request is stored, its line waits `ui.sendGraceSeconds` (3 by default, 0 for no wait)
  before the client gets it (`SendGrace`, run by `ScreenshotRequests`). The wait is time, not
  motion: the scale and Reduce Motion never shorten it. Quitting stores a live ink note still on its way to its card
  (`LiveNoteCards.storeForQuit`), then hands every waiting line over at
  once and waits up to 2 s for the clients (`releaseHeld`, 1.5 s for requests, then 0.5 s
  for comment deliveries, which the requests leave them, less when moves to the Trash used part of the 2 s first). Every hand-over records its request uncertain before the line leaves, so `prepared`
  means the line never went. When that record can't be written, the line does not go and the card
  says "Not sent". And a clear of the request, by `requests?clear=` or by the 50-request limit,
  stops its waiting send. So does deleting the card, before its file has moved to the Trash
  (`FolderWrites.Callbacks.cancelHeld`), also when the file then can't move and the card comes back. A live ink note's
  comments go back to their windows then, as with Don't send (`docs/live-ink-sent-pins.md`).
  So does a file leaving the watch folder another way (`ScreenshotRequests.fileRemoved`). A rename inside the folder
  carries its waiting sends to the new name, so Don't send on the renamed card still stops them.
- A live ink note's request is stored while its pins fly, so its files are written off the main thread first and `send` only moves them in
  (`ScreenshotRequests.storeAhead`). One write is usually under half a millisecond and now and then longer than a frame, so a new write goes there too.
  Until `send`, nothing outside `requests/ahead` has changed: at the 50-request limit the cleared record of the oldest request waits there, and it
  is used only when that request is still the oldest and has not changed since. Otherwise the record is written again, also when
  something else deleted that request's folder.
  Requests are written one after another, in the order they were sent.
- What a send carries is recorded in `comment-deliveries.json` (`docs/rules/live-comments.md`). While its line waits, that is saved off the main
  thread (`CommentDeliveries.save(later:)`). That line leaves only once it is on disk (`finishSaves`, which `Callbacks.handsOver` runs after the wait and at a quit), or a crash
  could show a comment that went as not sent. With no wait the line has left by then, and it is saved at once.
- A send reports on the card it was sent from. Once the request is stored the card
  carries a `SendNotice` (`ThumbnailController.showSending`). A failure before the request is stored leaves the drawing in
  the editor, so it shows there: the button reads "Not sent" and a popover on it gives the reason,
  both until a click elsewhere or Send again. A reply that was accepted and could not be made a card
  has no card to report on, so the card it answers takes a `replyFailed` notice, "Reply not shown"
  (`ScreenshotRequests.Callbacks.replyFailed`).
  A published reply is its own card and nothing else
  says it arrived.
- A send that reaches its client, accepted or queued by Codex, is recorded on the screenshot it was
  sent from as the `com.petepetrash.vignette.sent` attribute (`Agent.Sent`), which the card's tab
  shows (`docs/rules/agent-push.md`). A failed or uncertain
  send writes nothing, and a send cancelled with Don't send never gets an outcome.
- While the line waits, the card shows `.inGrace`: a ring round the logo that empties to the
  deadline, and a Don't send button, the only part of the overlay that takes presses. Core Animation runs the ring from
  the deadline (`GraceStroke`), so the app draws nothing while it empties. The button takes presses at its
  full place while the notice still grows out of the card's middle (`GrowsFromCentre`). The button
  and `vignette://unsend` both run the `unsend` action, which cancels every send of that file
  still waiting and clears the request: the card shows only the newest, and an older one would go
  out unseen. An editor card keeps its screenshot and goes back to no
  notice. A live ink note card is Vignette's own file, so it is discarded with its drawing
  (`FolderWrites.discard`).
- A Codex send's line is watched in the thread's queue until Codex takes it (`QueueWatch` in
  `CodexQueue.swift`).
- The send's answer is its notice: Queued for the session, with the reason and Don't send. Every
  later change only redraws the card's tab (`Callbacks.queueChanged`), so a card off screen does not
  come back for it. While the watch says the line is held, the tab reads "Queued for *session*" with
  an orange clock (`Card.Sent.queued`, from `ScreenshotRequests.queuedSend(of:)`). Hovering the tab
  turns the clock into Don't send, whose help is the reason. The Queued state comes from the live
  watch, never the `Agent.Sent` attribute, so after a relaunch the tab says Sent. Don't
  send on a queued line runs the same `unsend` action: it takes the overlay down at once and asks for
  `thread/queue/delete`. Removed clears the request, and the card says nothing, as for a send in
  its grace. The attribute goes back to the newest other send of the file that reached its client,
  so the tab still names an earlier queued line, or it goes. Already taken says "Codex had already started on it." under Sent, and
  a refusal says "Vignette couldn't remove it. You can delete it in Codex." under Queued
  (`Callbacks.laterAnswer`), with the watch going on. Don't send takes out only the line of the newest send
  to the session the tab names, since answers can come back out of order, and only when no send of the file in its grace is newer, so an earlier send's line,
  to this session or another, stays (`ScreenshotRequests.unsend(file:)`). A live ink note takes back
  its own request. Deleting the file cancels every send of it still in its
  grace and leaves every line of it a queue holds, since a queued line is a message to the session
  already (`ScreenshotRequests.fileRemoved`). The watch on that line goes on. A line the person deletes in Codex clears the
  request and puts the attribute back the same way, without a word. A thread Codex can no longer find ends the watch with a
  failure on the card.
