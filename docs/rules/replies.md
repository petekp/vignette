# Replies

- Two things are durable and
  different: **acceptance** means Vignette owns every byte of a reply, and is what the receipt a
  helper waits for acknowledges; **publication** means the reply is a card. Between them the reply's
  watch-folder name is reserved and excluded from every listing, so an interrupted import leaves
  nothing half-shown. `isVisible` is derived from the reply record, not a second ledger, and it
  fails closed: a file named `Agent reply <uuid>.png` with no `published` record is hidden, whoever
  wrote it. Naming one is refused the same way listing it is: a `file=` on a reserved reply
  answers `missing-file`, and `add` refuses a source with that name outright, since the copy would
  have no record and so could never be shown. Reservation persists the actual destination URL
  before copying. Visibility and origin use that location; a later screenshots-folder change does
  not move an existing reply. A published reply the person renames inside the folder keeps its
  record, which records the new location as `renamedTo`, so its card keeps Reply. Cleanup never
  reads `renamedTo`: it removes only unpublished outputs, at their reserved name. Startup loads the records before the watcher starts, then waits for
  successful current-folder inventory before recovery. Deletion needs confirmed absence in the
  reply's own folder. Locationless published records are retained conservatively.
  `Drawings.installReply` writes one complete drawing before publication. Recovery reuses a valid
  checkpoint's geometry and point scale.
  Clearing commits the terminal request record before removing payloads and unpublished outputs.
  Each inventory looks again for payloads that came after a clear, off the main thread
  (`ClearedRequestFolders.sweepPayloads`): reading hundreds of folders can stall a flight under way.
  A failed commit retains the state and files. Late transport outcomes report delivery without
  reopening the request. Cleanup uses recorded locations and replays after restart; unresolved
  output cleanup prevents retention pruning. Completed cancellation records remain untouched on
  later scans; failed record writes remain pending until persistence succeeds. Published files
  remain the person's.
  At `maxLiveRequests` a send stores its new
  candidate before clearing the oldest of 50 open requests. Failed retirement discards the
  unsubmitted candidate. A pre-existing over-limit store requires explicit clearing before Send.
  Cleared request folders are removed after a week only when no published reply or unfinished
  output cleanup still needs their records. Such a folder is moved to `requests/removed` in one rename and deleted off the
  main thread, so no launch loads half of one (`ClearedRequestFolders.remove`). Loading and each inventory look for them, not a send.
- A `vignette://` URL has no authenticated sender, so a reply is authorized by a per-request bearer
  secret in the request's own directory. The request line names only the image
  (`ScreenshotRequests.requestLine`, "From the user: [From Vignette: …]", then "The screenshot shows Safari and Xcode." when
  `sendCaptureApps` is on and the file keeps app names (`docs/rules/capture.md`), then `sendInstructions` from settings.json),
  and the skill tells the agent that the
  ticket is `ticket.json` beside it and the helper is the skill's own `scripts/reply`, so an agent
  without the skill can read the drawing but not answer with one. Words alone on the agent's own
  image (`Record.unchanged`) name the card's file and the ticket instead. The secret never travels in the
  line, because `[url]` logs every URL.
- A reply answers the person's pins with `comments`, each the agent's words on one pin, named by
  its id (ADR 0032). The helper's `--comments` takes numbers too and turns them into ids from the
  request's `pins.json`. `ReplyProtocol.check` refuses a pin the request did not send when the
  reply is accepted. `--resolve` resolves pins the comments answer (`resolved-pins.md`). A reply without its own image, unless it is a live ink answer, goes on the request's `base.png` when it has
  one, and its card holds the request's pins, each answer added as the agent's comment and timed
  by `Reply.accepted`, so a rebuilt card says the same. Each answer keeps the request's session and
  the name the send's card gave it (`Record.sent`). A request without `base.png` takes no
  comments, and its replies go on `image.png` with no pins.
- The reply helper is the app's own binary. `AppDelegate.main` hands `<binary> reply …` to
  `ReplyCommand` before an `NSApplication` exists, and it exits, so the app never starts. The
  skill's `scripts/reply` reads the ticket's
  `app` with `plutil` and runs that bundle's `CFBundleExecutable` only when its Info.plist has
  `VignetteReplyCommand` (project.yml): a binary without the command would start the app and
  replace the running instance. The ticket decides what runs, so the script takes only a ticket in
  `<requests>/<request id>/`, where `<requests>` ends in `<that app's bundle id>/requests` and is
  either the folder in the script's own `requests_root=` line or
  `$HOME/Library/Application Support/<bundle id>/requests`. `AgentPlugin.stage` writes the copy's
  own requests folder (`ScreenshotRequests.defaultRoot`) into that line of the staged script, so the
  helper in a copy's plugin takes that copy's tickets wherever `Launch.dataHome` put them, whatever
  the agent's `HOME`. The folder is in the script itself because a file read from beside the
  script follows `$0`, which the caller chooses: a link to the helper, or `sh reply` found on
  `PATH`, would read a file the caller wrote. The repo's copy leaves the line empty, so a skill linked from the repo takes only the `HOME`
  folder. The command writes its bundle into the requests folder, which is under
  `~/Library/Application Support`. Codex's sandbox refuses that write, so the helper's first run there
  exits 1 with "cannot write the reply bundle", and it works once Codex is approved to run it outside
  the sandbox.
