# Where Send starts

This file says which session the toolbar's target starts on. The bar is in `annotator-toolbar.md`.
A live ink note's target starts by its own rules, in `docs/live-ink-sessions.md`.

- Send starts first on the image's unsent pick: the session the person picked by hand for words of
  this image that have not arrived (`ScreenshotRequests.unsentPick(of:)`). Don't send, a failed
  delivery, one that may not have arrived and a send still in its grace all leave one (Pete,
  2026-12-22: "I would keep the pick for that card until it is sent"). It is `handPick` in the send's
  `request.json`, so each image has its own, and a relaunch or a rename keeps it. A cleared request
  keeps it as long as its folder stays, 7 days from the last write to its record. It ends when a send of
  the image arrives, to any session (`endPicks(before:)`). Another pick on that image replaces it, sent
  or not (`repick`); an image without one keeps no pick until its first Send. An image with one takes no
  target from the image before while its sessions are listed, so the bar offers Copy until then. A card
  that offers Reply still does. It counts as a hand pick, so a comment that tags its agent goes there, from
  the opening on (`Model.handPick`). Until an answer lists it, nothing settles. Once every client has
  answered afresh without it, the rules below decide, so a New session row whose start never ran
  leaves nothing to open on. A Codex thread is the exception when Codex listed no thread at all. That
  can be a failed listing, and Vignette cannot tell it from a thread that ended, so Send starts on no
  session and the bar shows "Choose a session", whose tooltip says why (`Answer.asksForPick`, `ToolbarView.unlistedPickTip`; Pete, 2026-12-23: "Ask me to
  pick"). The words stay with the card. When a list kept from before had put the thread on the bar and
  the person is writing its message, the thread stays, because the message field leaves with it and
  letters would be lost (`Model.answered`; Pete, 2026-12-23: "Keep it while I type"). A later answer that lists the thread takes it, unless the
  person has picked another. When Codex listed other threads, this one has ended.
- Next is the image's last session, the one its pin comments go to
  (`live-comments.md`, `AppDelegate.lastSession`), so the bar and the popover name the same
  session (Pete, 2026-11-27). It is the session that showed the image, when the image opened from a
  card an agent showed with `vignette://show` and that call named its session (`session=`). The
  opening keeps that session (`StackModel.openedShown`, set by `ThumbnailController.shownCardOpens`),
  in memory only, so the next opening, a page to the image beside it included, starts without it.
  Send's choice marks it `showedIt` (`DestinationChoice`). Otherwise it is the newest of the
  sessions the image's agent comments, its sends and its reply came from, then the session that
  pushed it, and Send's choice marks it `last`. Either comes before the kept pick: the kept pick says
  where the person has been sending lately, and this session asked about this very image (Pete,
  2026-11-25). Until an answer lists it, nothing settles, as for the kept pick. Once every client
  has answered afresh without it, the rules below decide. A Codex thread or an Antigravity
  conversation is asked for by its id (`SessionListing.readByID`).
- Otherwise Send starts on the kept pick when there is one: the
  session the person picked in the target's menu and then sent to (`DestinationChoice.KeptPick`,
  `AnnotationController.keptPick`). It holds for 10 minutes after the send that set it, and each
  Send to it starts the 10 minutes again. Pete's runs of sends to one session had gaps under 6
  minutes, and a short window drops a pick once he moves to other work. An image that opened on it
  renews it when sent there, however long the editor stayed open (`KeptPick.after`). It comes before every rule
  below, the Codex app's thread included, so one rule says where Send starts. It ends at the next
  opening, send elsewhere or Reply after its 10 minutes, when a Send goes to another hand pick, which is kept instead, or when every client
  has answered afresh without it, its agent's list holding other sessions: an agent that listed
  none may have failed to answer, so the image starts on the usual choice and the pick stays. A session that `/clear` gave a new id is gone: no guess at the
  same one replaces it, since no send in two weeks of Pete's log was refused as cleared. A pick that
  is never sent keeps nothing, so a first send is never surprised. A Reply neither sets, refreshes
  nor ends it, and a card that offers Reply still offers Reply. It is kept in memory only. Codex
  and Antigravity list only the sessions used last, so a kept Codex or Antigravity session is asked
  for by its id (`SessionListing.list(including:)`). When the Codex app shows another thread, the
  same listing reads that one by its id too, so the menu lists both. Otherwise Send starts on the
  session you came from (`DestinationChoice`). When the app before Vignette
  (`FocusReturn.previousApp`) was the Codex app, that is the thread it shows, or else the Codex
  thread used last; herdr's focus is ignored then, because herdr keeps a focused pane while its
  terminal is behind. A capture that shows another app's windows more than the Codex app's, such
  as Herdr's inbox panel taken while the Codex app stayed in front, sets that rule aside
  (`DestinationChoice.appRuleApplies`, `CaptureRect.owners`). The thread it shows comes from the app's own log (`AgentApp.shownThread`):
  each time its window moves to another page, the app logs the page's route, and `/local/<id>` is a
  thread. That is a log line, not an interface, so a build that drops it gives the thread used last.
  Accessibility cannot say: the app's window has had no page in its accessibility tree since the
  app left Electron in late September 2026 (openai/codex#25740). A thread older than the list is
  read by its id (`thread/read`). A Codex thread is named the way the app names it
  (`CodexConnection.name(of:)`).
  Otherwise, when the Herdr app runs, it is the session in Herdr's focused pane, or the one agent
  session in that pane's tab when the pane runs none. `DestinationChoice` applies Herdr's focus to
  Claude Code sessions only (`DestinationChoice.markedByHerdr`). Else it is the session used last.
  `HerdrFocus` reads the focus with three calls at once, each 5 to 20 ms (measured 2026-11-12):
  `herdr-app status` names the focused pane and its tab, `herdr-app ls` places each terminal in a
  tab and a pane, and `hc connect`'s `terminal.list` gives each terminal's foreground process and
  labels. The status's `agent` field is never read: it named a stale terminal. The focused
  terminal is the one in the focused pane. When the focus is on the inbox mod's panel, it is the
  terminal whose `inbox.panel` label names that panel. A terminal's session is the listed Claude
  Code session whose plugin inbox belongs to its foreground process, which follows `/clear`. When
  none does, the inbox mod's `inbox.session` label names it, unless another terminal runs that
  session. Herdr names a terminal's agent only once its program reports a status, and a Claude Code
  that `hc` started may never report, so a terminal Herdr shows running nothing still counts when
  its process is a listed Claude Code session. A closed Herdr window, a timeout, an
  answer that does not parse, or a status whose tab is not the focused terminal's marks nothing,
  and logs `[herdr] no focus: <reason>` when the reason changes, then `[herdr] focus read again`.
  The target settles once, from the first answer that names a focus (herdr's comes in
  about 60 ms, before the bar is up), or else from the whole list (`Model.answered`). With a kept
  pick, nothing settles until an answer lists the kept session, or every client has answered afresh
  without it. A kept Claude Code session settles with Claude Code's first answer, as herdr's focus
  does. A kept Codex thread settles at once from the kept list when the list has it, else from the
  fresh one. A target carried from the image before stays until then, so the bar never shows a
  third session between the two. After that it
  changes only when its session is gone, so it never changes under the pointer. Codex's list is kept (`AgentConnection.keepsList`, `SessionListing`): an opening editor answers
  from the last one at once and asks for a fresh one, which comes in about 0.1 s for the five
  threads used last (`AppServer.listLimit`), and it is asked for again at launch, on a capture and
  when the stack opens. Claude Code's list is always asked afresh, and Herdr's focus, which
  moves whenever you change panes, is read in the same job right after it (`HerdrFocus`), so the
  focus comes with Claude Code's first answer. Coming from the Codex
  app, a kept list that holds the shown thread settles the target at once; one that does not waits
  for the fresh list, since the thread may be newer.
- Send does not guess the session from what the capture shows, though a live ink note on a local page does
  (`docs/live-ink-sessions.md`). On 113 sends scored in October 2026, the start Send had then was right 78
  times. The session the captured window showed was right 16 times of 38, and the session whose edited
  files best matched the text in the picture 52 of 97.
