# Working on Vignette

Vignette is meant to be modified. This file is the onboarding for a person or an agent: the
guardrails, and a map to `docs/rules/`. `docs/adr/` records the
decisions that are hard to reverse, one file each, with what was weighed. Add one when a change
makes such a decision, and mark the old one superseded when one reverses it. A superseded ADR says
what was true when it was written: where one disagrees with `docs/rules/` or the code, the rule and
code are current. A dated note in `docs/` is either a proposal that is
not built, which `docs/TODOS.md` names, or one that a public guide still links.

## Before you change an area

The rules for each part of the app are in `docs/rules/`. Before changing a file or doing a task
this list names, read every file its entry points to. A test file goes with the source file it
tests. A new rule goes in its area's file, and a new area gets a file and an entry here.

- Before launching or driving the app, reading its log or `[state]`, or changing `Commands.swift`,
  `StateReport.swift`, `Log.swift` or `Launch.swift`, read `docs/rules/driving-the-app.md`. Its
  first section is what every test launch keeps to. Its scratch settings file is in the
  settings.json rule of `docs/rules/settings.md`.
- Before writing words a person reads, or naming a URL id, log tag, settings key or identifier,
  read `docs/rules/words.md`: Vignette has no toasts, a label says draw and a name says annotate.
  `docs/glossary.md` is Vignette's vocabulary.
- Before adding or changing an animation, a display link or how frames are counted (`FrameMeter.swift`), read `docs/rules/motion.md`. Before
  changing `project.yml`, signing or a `scripts/check-*.py`, or when a check fails, read
  `docs/rules/build-and-checks.md`.
- Before measuring a flicker or a stutter, running or changing the end-to-end tests
  (`scripts/e2e/`, `scripts/measure/`), or testing Send without a real session, read
  `docs/rules/testing.md`.
- `docs/releasing.md` says what a release must pass, how to cut and publish it, and how to write
  its release notes.
- Before changing `Settings*.swift`, `UITweaks*.swift`, `TweakCatalog*.swift`,
  `AppleScreencapture.swift`, `DebugPanel.swift` or `ThisMac.swift`, or adding a number a person
  might tune, read `docs/rules/settings.md`.
- Before changing `GlobalEvents.swift` or `KeyMonitors.swift`, or listening to presses, keys or pointer moves in other
  apps, read `docs/rules/global-events.md`.
- Before changing the shortcut, the watcher or a screenshot's file (`HotKey*.swift`,
  `ModifierTap.swift`, `KeyQuiet.swift`, `KeyMonitors.swift`, `CaptureOrigin.swift`, `ScreenshotWatcher*.swift`,
  `ScreenshotKey.swift`, `Screenshot.swift`, `FolderWrites*.swift`), or how a recording or an
  iCloud file is read, read `docs/rules/capture.md`.
- Before changing setup, the Settings window or the menu bar icon (`Setup*.swift`,
  `SettingsWindow.swift`, `SettingsView.swift`, `SettingsRows.swift`, `SettingsMasthead.swift`, `MainMenu.swift`, `MenuBarIntro*.swift`, `IntroFunnel.metal`,
  `IntroLab.swift`, `FunnelFlight.swift`, `DropLanding.swift`, `PermissionRow.swift`,
  `AccessibilityPermission.swift`, `AccessibilityExtras.swift`, `StatusCount.swift`, `AccessibilityGuide*.swift`, `AppLocation.swift`, `LoginItem.swift`, `Updater.swift`, `BuildInfo.swift`,
  `ProblemReport.swift`, `PickerQuestion.swift`, `SystemPrompts.swift`), read `docs/rules/setup-and-updates.md`. The status item's place is in
  `docs/rules/capture.md`.
- Before changing the stack or the corner (`Stack*.swift`, `UndoTimeline*.swift`, `OlderShots.swift`, `CardPictures.swift`,
  `Shown.swift`, `ShownOverlay.swift`,
  `CornerPresentation.swift`, `CornerKeys.swift`, `CardView.swift`, `CardColumn.swift`, `CardState.swift`, `RecordingBadge.swift`,
  `SelectionStrip.swift`, `Stitch.swift`, `Dock.swift`, `BackdropPanel.swift`, `FocusReturn.swift`,
  `DragSourceView.swift`, `CheckCoin.*`, `CheckLab.swift`), read `docs/rules/stack.md`,
  `docs/rules/corner-presentation.md` for who holds the keys,
  `docs/rules/stack-column.md` for the long column, `docs/rules/undo-timeline.md` for Undo, and `docs/rules/flights-and-presses.md` for the
  matte and the flights in and out of the column.
- Before changing how a deleted card peels off and comes back (`Peel*.swift`, `Peel.metal`,
  `StackSlots.swift`, `ThumbnailController+Peel.swift`, `ThumbnailController+Lifts.swift`), or how
  `CardView.swift` draws a card at rest, read `docs/rules/peel.md`.
- Before changing a flight, a press or an animation (`TransitionLayer*.swift`, `Flight*.swift`,
  `OutsideClick.swift`, `AfterCommit.swift`, `Anim.swift`, `Tween.swift`, `Motion.swift`, `WindowRemoval.swift`,
  `Config.matte`), read `docs/rules/flights-and-presses.md`, and
  `docs/rules/stack.md` for the card shadow a flight must match.
- Before changing how a field of the annotator keeps the keys when another app comes forward
  (`TypingHold.swift`, `TypingKeeper.swift`, `TypingKeyTap.swift`), read `docs/rules/typing-keys.md`.
- Before changing `AnnotationRun.swift`, `AnnotatorTransition.swift`, `AnnotationWindow.swift` or
  `DimPanel.swift`, read `docs/rules/annotator.md`.
- Before changing `AnnotatorToolbar*.swift` or `ToolbarOffer.swift`, read
  `docs/rules/annotator-toolbar.md`. Before changing `HeldToolLetter.swift`, read
  `docs/rules/editor-and-drawings.md`. Before changing `DestinationChoice.swift`, `AgentApp.swift` or
  where Send starts, read `docs/rules/send-start.md`; `DestinationChoice+LiveNote.swift`, where a live ink note starts,
  `docs/live-ink-sessions.md`; `SessionMenu*.swift`, `SessionControlFace.swift`, `*AtSearch*.swift`, `InboxSummaries.swift`, `LinkReport.swift` or
  the target, `docs/rules/session-menu.md`, and `session-search.md` for the `@`. Read `docs/rules/send.md` for what Send does.
- Before changing `GlassShade.swift`, or putting words on glass, read `docs/rules/glass.md`.
- Before changing how a comment's popover is drawn, opens or closes (`PopoverMotion.swift`, `PopoverOutline.swift`, `PopoverPanel.swift`, `PopoverPressCatcher.swift`, `SecondClickPanel.swift`, `PopoverEdge.swift`, `PopoverEdgeFade.swift`,
  `PinPopoverPanel.swift`, `PinPopoverWindow.swift`, `HangingPanel.swift`, `HangingPopover*.swift`), read `docs/rules/comment-popovers.md`.
- Before changing the line above a picture that was sent, or when its words leave the message field (`SentMessage.swift`,
  `SentLineView.swift`, `SentMenu.swift`, `SentWordsCard.swift`, `PressArea.swift`, `AnnotationController+Sent.swift`), read `docs/rules/sent-line.md`.
- Before changing `Zoom.swift` or `AnnotatorZoom*.swift`, read `docs/rules/zoom.md`.
- Before changing the editor, a mark, a pin or a drawing (`Editor*.swift`, `Drawing.swift`, `DrawingFile.swift`,
  `CopiedItems.swift`, `Drawings*.swift`, `DrawingStore*.swift`, `Mark*.swift`, `Pin*.swift`, `GelLook.swift`, `GlassLook.swift`, `Card.swift`,
  `AgentMarks.swift`, `AgentPins.swift`, `RenderingQueue.swift`, `Clipboard.swift`, `DragItems.swift`,
  `CanvasView.swift`, `Leftovers.swift`), read `docs/rules/editor-and-drawings.md`, `pins.md`,
  `pin-popover.md` and `pin-popover-place.md`. `docs/editor.md` is how the editor behaves.
- Before changing code that decodes or holds an image, read `docs/rules/memory.md`.
- Before changing Send, a send's notice on its card, or a session list (`CardNotices.swift`,
  `AgentAddress.swift`, `*Connection*.swift`, `AntigravityServer.swift`, `ClaudeInbox.swift`, `ClaudeReadRule.swift`,
  `ClaudeSessionStart.swift`, `AppServer*.swift`, `HerdrFocus.swift`, `SessionListing.swift`,
  `SessionStarts.swift`, `SessionPlaces.swift`, `SessionShowing.swift`, `SendGrace.swift`, `GraceRing.swift`, `SendOverlay*.swift`, `CodexQueue.swift`,
  `SubmissionOutcome*.swift`, `Subprocess.swift`), read `docs/rules/send.md`.
- `docs/codex-issues.md` tracks the open problems with Codex and the Codex app, and how Codex works.
  Read it before changing anything that talks to Codex, add to it what you find, and delete an entry
  once it is fixed.
- Before changing `ScreenshotRequests*.swift`, read `docs/rules/send.md` and
  `docs/rules/replies.md`. Before changing a reply (`ScreenshotRequestRecords.swift`, `ClearedRequestFolders.swift`,
  `ReplyProtocol*.swift`, `ReplyCommand*.swift`, `skills/vignette/scripts/reply`), read
  `docs/rules/replies.md`, and `docs/rules/agent-push.md` for a reply's title.
- Before changing a decision an agent asks (`Decision*.swift`, `PushCommand.swift`), read
  `docs/rules/decisions.md`, and `docs/rules/replies.md` for the protocol that carries it.
- Before changing the `add` command, `Agent.swift`, `AgentBadge.swift`, `AgentTitle.swift`,
  `AgentTitleView.swift`, `TitleBackdrop.swift` or `FlightCaption.swift`, read
  `docs/rules/agent-push.md`.
- Before changing `agent-plugin/`, `skills/vignette/`, `AgentPlugin*.swift` or `AgentTools.swift`,
  read `docs/rules/agent-plugin.md`.
- Before changing the states or transitions of a type `docs/state-machines.md` maps, find the
  type in its Index and read the one file in `docs/state-machines/` that the row names. Those files
  map the app's state machines and the invalid states found in them. Each is under 5,000 tokens.
- `Sources/Live*.swift`, `ModifierChord.swift` and `InkStroke.swift` are live ink, comment pins on the
  live screen. `docs/live-ink.md` says which file owns which part and links its rules, and
  `docs/live-ink-checks.md` how to check a change: read them before changing those files or the `vignette` skill's live ink answers.
  `KeyMonitors.swift` waits until the app is trusted for Accessibility, where Vignette asks for it (before 27.3), then
  installs the double tap's key monitors and live ink's chord tap, or the chord's monitors when
  the app may not listen to keys or macOS refuses the tap.
- Before changing the Annotation Studio (`AnnotationStudio*.swift`), where a live comment is tuned, or a way for a
  comment to finish (`CommentFinish.swift`), read `docs/rules/settings.md`.
- Before changing live ink's demo, in the Live Ink tab and on setup's live ink page (`InkDemo*.swift`), read
  `docs/rules/ink-demo.md`.
- Before changing live ink's other files (`CopyCrossing.swift`, `Ink*`, `SetupInk*.swift`, `Note*.swift`,
  `*Driver.swift`, `Responder*.swift`, `SentPins*.swift`, `JSONLinesProcess.swift`, `CodexIsolation.swift`,
  `CodexRollout.swift`, `CodexSignIn.swift`, `Microphone*.swift`, `*Transcriber.swift`,
  `HangingPopover*.swift`, `PopoverPlace.swift`,
  `ScreenRecording.swift`, `ScreenSpots.swift`, `ScreenLink.swift`, `ResultCard.swift`,
  `SpokenTurns.swift`, `VoiceCaret.swift`, `AppDelegate+LiveInkOffer.swift`), read `docs/live-ink.md`.

These files hold code for several areas. Read the file for the part you change:

- `ThumbnailController*.swift`: `stack.md`; `annotate(_:from:)` and `rename`, `capture.md`; the
  annotation run and `leavesAtOnce`, `annotator.md`; `hover(landing:)` and
  `swallowSecondClick`, `flights-and-presses.md`; `setDrawings` and `showNotCopied`,
  `editor-and-drawings.md`; `showSending` and the send notices in
  `ThumbnailController+Notices.swift`, `send.md`; `applyTweaks`, `settings.md`.
- `AnnotationController*.swift`: `open`, `abandon` and `opening`, `annotator.md`; `show`,
  `landed`, `probeEvents`, `take`, `removal` and `fitBeforeHide`, `flights-and-presses.md`;
  `moveFrame` and the zoom, `zoom.md`; `offerTyping`, `annotator-toolbar.md`; the title
  (`AnnotationController+Title.swift`), `agent-push.md`; `applyTweaks`, `settings.md`.
- `AppDelegate*.swift`: `main` and the reply command, `replies.md`; `connections` and Send,
  `send.md`; the plugin's install, `agent-plugin.md`; setup and the menu bar icon, `setup-and-updates.md`; the live comments in its menu (`AppDelegate+WaitingComments.swift`), `docs/live-ink-pins.md`; Copy on
  a card (`copyAnnotated`), `editor-and-drawings.md`.
- `EditorView*.swift`: `editor-and-drawings.md`; `setSize`, `restDelay` and the zoom steps,
  `zoom.md`; `takesKey` and `enterCanvas`, `annotator-toolbar.md`; `take`, `flights-and-presses.md`.
- `Thumbnailer*.swift`: `memory.md`; `lookUp`, `loadCard`, `download` and `posterFrame`,
  `capture.md`.
- `TransitionLayer.swift`: `flights-and-presses.md`; `converge`, `stack.md`; `Caption`,
  `agent-push.md`.
- `Config.swift`: an action, Adding things below; `kinds`, `capture.md`;
  `matte`, `flights-and-presses.md`.

## Layout

- `Sources/` Swift menu bar app. `AppDelegate.swift` wires everything; `Config.swift` holds the actions.
- `scripts/build.sh` regenerates the Xcode project and builds the app.
  `scripts/run.sh` does that, waits for the old process to exit, and relaunches. `scripts/build.sh
  --test` also runs the unit tests in `Tests/` (the `VignetteTests` target compiles `Sources/`
  itself; it never launches the app). `--derived-data <path>` builds into another folder, which
  leaves `build/`, and an instance running from it, untouched.
  `scripts/build.sh --test` fails when a file in `Sources/` has no filename or glob in this map.
- `media/trailer/trailer.py all` records the trailer from the current source: it builds a stage copy
  of the app with its own bundle id, sets up a desktop with Postcard in Chrome and the trailer's own
  Claude Code in Ghostty, with the stage copy's plugin, drives every beat while it records the
  screen, and cuts the result from `beats.toml`. `trailer.py claude` signs that Claude Code in once.
  A take holds the screen for 5 to 8 minutes.
- `Sources/Identity.swift` reads the bundle id, name, and URL scheme from the bundle and derives
  the log name, the status item's autosave name, the Application Support folder, and the Carbon
  hotkey signature from them, so a fork renames in project.yml only. A second launch of
  the same bundle id quits the older instance (`[app] replacing older instance`).

## Adding things

- An action: add a `ShotAction` to `Config.actions` and a method on the `Actions` protocol. Its
  `placement` decides whether it is a hover button on a card, a button in the selection strip, or
  both; `key` gives it a shortcut inside the recent stack; `kinds` says whether it takes
  recordings as well as screenshots. It is a `vignette://<id>` URL either way.
  Actions always receive a list of screenshots: in the order the cards were selected when the
  stack runs them, and in the order a URL names its `file=` parameters otherwise. `annotate` opens
  the first of them and queues the rest, since the annotator holds one image; its `ok` line says
  which is opening and how many there are (`ok <name> 1 of 3`), and each later card logs one
  `[annotate] next <name> 2 of 3`.
- An editor tool: add an `EditorCore.Tool` case with its label, key and SF Symbol, and handle it
  in the core's presses and drags. The toolbar shows every case.
