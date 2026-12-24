# Vignette's state machines

These files map every state machine in the app: the reducers written as one, and the state spread
over flags, optionals, ids and timers that behaves as one. For each it gives the states, the
events, the transition table and the invariants, and where each invariant is checked. After the
machines, [Findings](state-machines/findings.md#findings) lists the invalid states and transitions the code can reach, with
the evidence for each, and [Issues](state-machines/issues.md#issues) groups the confirmed ones into fixes.

Keep them current. A change that adds a state, an event, a timer or a callback to one of these
machines updates its section in the same commit. A new finding goes in [Findings](state-machines/findings.md#findings) with
its evidence and status. A map names a symbol and the file it is in, never a line number, which
drifts with every edit. The findings and issues cite lines at the commit they name.
`scripts/check-map-line-numbers.py`, run by `scripts/build.sh --test`, fails a map that cites a line.

## Terms

- **State machine**: anything whose next behaviour depends on what happened before. Here that is
  either an **explicit** machine, a type with a `Phase` or `reduce(_:)`, or an **implicit** one:
  several properties that only make sense together, such as a flag, an optional and a timer.
- **Event**: one input to a machine, by its name in the code. A **late answer** is an event that
  answers an earlier effect, such as a park, a decode, a rendering or a session list, after the
  thing it was for has moved on.
- **Same-turn answer**: an effect answered inside the event that asked for it, in one run-loop
  turn. `EventHold` (`AnnotationRun.swift`) queues such an answer and runs it after the event
  being handled, so no event runs nested inside another.
- **Opening**: one screenshot's time in the annotator (`Opening`, `AnnotatorTransition.swift`).
  The run mints an id per opening and never reuses one, so an answer that names an old opening
  is recognised and dropped.
- **Invariant**: something that holds in every state the machine can reach. Each one names where
  it is checked: a test, a guard in the code, or nothing.
- **Reachable invalid state**: a state or transition that breaks an invariant, together with a
  concrete sequence of events that gets there in the shipped code.
- **Confirmed**: a reachable invalid state with a traced sequence (file and line), and a unit
  test that fails before the fix. **Plausible**: a traced sequence that no unit test can reach yet,
  or one with a step that could not be checked. Confirmed findings are fixed under an issue. A
  plausible finding is fixed only when its Status line says so.

## How to read a transition table

Rows are states, columns or the second cell are events, and each cell is `next state; effects`.
`—` means the event changes nothing in that state. A cell marked **(fixed)** names a row a fix
changed, and the finding that changed it.

This file is the index. Each file below is under `docs/state-machines/`; the table says which one holds a machine and which Swift types it maps. A new machine goes in the file for its area, with a row in the table. When no file fits, it gets a new file. A file stays under the size hook's 5,000 tokens, so a file that fills up is split between two machines.

## Index

| Machine | Swift types | File |
|---|---|---|
| AnnotatorTransition | `AnnotatorTransition` | [annotation-run](state-machines/annotation-run.md) |
| AnnotationRun | `AnnotationRun` | [annotation-run](state-machines/annotation-run.md) |
| EventHold | `EventHold` | [annotation-run](state-machines/annotation-run.md) |
| ThumbnailController, the run's effect layer | `ThumbnailController` | [annotation-run-effects](state-machines/annotation-run-effects.md) |
| AnnotationController session | `AnnotationController` | [annotation-run-effects](state-machines/annotation-run-effects.md) |
| TitleReveal | `TitleReveal` | [annotation-run-effects](state-machines/annotation-run-effects.md) |
| WindowRemoval | `WindowRemoval` | [annotation-run-effects](state-machines/annotation-run-effects.md) |
| OutsideClick | `OutsideClick` | [annotation-run-effects](state-machines/annotation-run-effects.md) |
| FocusReturn | `FocusReturn` | [annotation-run-effects](state-machines/annotation-run-effects.md) |
| TransitionLayer flights | `TransitionLayer` | [flights](state-machines/flights.md) |
| TransitionLayer panel and press | `TransitionLayer` | [flights](state-machines/flights.md) |
| FlightPress | `FlightPress` | [flights](state-machines/flights.md) |
| Tween | `Tween` | [flights](state-machines/flights.md) |
| AnnotatorZoom | `AnnotatorZoom` | [zoom-and-panels](state-machines/zoom-and-panels.md) |
| Zoom glue: `fitBeforeHide` and `hideWindows` | `AnnotationController` | [zoom-and-panels](state-machines/zoom-and-panels.md) |
| DimPanel | `DimPanel` | [zoom-and-panels](state-machines/zoom-and-panels.md) |
| DecisionLight | `DecisionLight`, `DecisionLightLayer` | [decision-light](state-machines/decision-light.md) |
| BackdropPanel | `BackdropPanel` | [zoom-and-panels](state-machines/zoom-and-panels.md) |
| CornerPresentation | `CornerPresentation` | [corner](state-machines/corner.md) |
| CornerKeys window side | `CornerKeys` | [corner](state-machines/corner.md) |
| Panel visibility and dismissal in ThumbnailController | `ThumbnailController` | [corner](state-machines/corner.md) |
| Lone thumbnail timer, `leaveTimer` | `ThumbnailController` | [corner](state-machines/corner.md) |
| CardNotices and its posting timers | `CardNotices`, `StackModel`, `ThumbnailController` | [card-notices](state-machines/card-notices.md) |
| Shown state and the waiting `show` calls | `StackModel`, `ThumbnailController`, `ShowQueue` | [corner](state-machines/corner.md) |
| Stack selection, focus and hover | `StackModel` | [stack](state-machines/stack.md) |
| Stitch converge | `ThumbnailController` | [stack](state-machines/stack.md) |
| UndoTimeline | `UndoTimeline`, `ThumbnailController`, `FolderWrites` | [stack](state-machines/stack.md) |
| shiftUp and card entrance | `ThumbnailController` | [stack](state-machines/stack.md) |
| StackSweep | `StackSweep` | [stack](state-machines/stack.md) |
| HotKey | `HotKey` | [stack](state-machines/stack.md) |
| ModifierTap and KeyMonitors | `ModifierTap`, `KeyMonitors` | [stack](state-machines/stack.md) |
| StackSwipe | `StackSwipe` | [stack](state-machines/stack.md) |
| StackAreaReader | `StackAreaReader` | [stack](state-machines/stack.md) |
| OlderShots | `OlderShots`, `ThumbnailController` | [stack-column](state-machines/stack-column.md) |
| CardPictures | `CardPictures`, `ThumbnailController` | [stack-column](state-machines/stack-column.md) |
| CardColumn built cards | `CardColumn`, `StackModel`, `StackLayout` | [stack-column-built-cards](state-machines/stack-column-built-cards.md) |
| StackModel.liftLeft | `StackModel`, `ThumbnailController` | [stack-column-built-cards](state-machines/stack-column-built-cards.md) |
| StackGap | `StackModel`, `ThumbnailController` | [peel](state-machines/peel.md) |
| PeelSheets.Sheet | `PeelSheets`, `PeelStage` | [peel](state-machines/peel.md) |
| StackModel.carried | `StackModel`, `ThumbnailController` | [stack-column-built-cards](state-machines/stack-column-built-cards.md) |
| EditorCore | `EditorCore` | [editor-core](state-machines/editor-core.md) |
| HeldKey | `EditorCore`, `EditorView` | [editor-core](state-machines/editor-core.md) |
| HeldToolLetter | `HeldToolLetter` | [editor-core](state-machines/editor-core.md) |
| EditorView session | `EditorView` | [editor-view-and-drawings](state-machines/editor-view-and-drawings.md) |
| MarkLayers text bitmap | `MarkLayers` | [editor-view-and-drawings](state-machines/editor-view-and-drawings.md) |
| The open pin's popover | `PinPopoverWindow`, `PinPopover`, `HiddenPopoverKey` | [pin-popover](state-machines/pin-popover.md) |
| TypingField | `TypingField` | [editor-view-and-drawings](state-machines/editor-view-and-drawings.md) |
| Drawings | `Drawings`, `DrawingStore` | [editor-view-and-drawings](state-machines/editor-view-and-drawings.md) |
| Rendering and clipboard promise | `RenderingQueue`, `Clipboard`, `DragItems` | [editor-view-and-drawings](state-machines/editor-view-and-drawings.md) |
| DragSourceView press | `DragSourceView`, `StackModel` | [editor-view-and-drawings](state-machines/editor-view-and-drawings.md) |
| AnnotatorToolbar.Model: target and offer | `AnnotatorToolbar.Model` | [toolbar](state-machines/toolbar.md) |
| Kept pick: AnnotationController.keptPick | `AnnotationController`, `DestinationChoice.KeptPick` | [toolbar](state-machines/toolbar.md) |
| ToolbarOffer | `ToolbarOffer` | [toolbar](state-machines/toolbar.md) |
| Send progress: sending, failure | `AnnotatorToolbar.Model` | [toolbar](state-machines/toolbar.md) |
| Bar presence: shown, hideGeneration, sliding | `AnnotatorToolbar.Model` | [toolbar](state-machines/toolbar.md) |
| Keyboard focus: focus, keyed, tookKeysOnOpen, toolLetter, heldLetter | `AnnotatorToolbar.Model` | [toolbar](state-machines/toolbar.md) |
| HeldToolLetter | `HeldToolLetter` | [toolbar](state-machines/toolbar.md) |
| Target menu pick | `AnnotatorToolbar.Model` | [target-menu](state-machines/target-menu.md) |
| `@` search in the message field | `AnnotatorToolbar.atSearch` | [target-menu](state-machines/target-menu.md) |
| SessionListing | `SessionListing` | [destinations](state-machines/destinations.md) |
| AppDelegate.refreshDestinations and listDestinations | `AppDelegate` | [destinations](state-machines/destinations.md) |
| DestinationChoice | `DestinationChoice` | [destinations](state-machines/destinations.md) |
| ClaudeCodeConnection: submit, preflight, start | `ClaudeCodeConnection`, `ClaudeCodeConnection.Inbox` | [destinations](state-machines/destinations.md) |
| HerdrLauncher.start | `HerdrLauncher` | [destinations](state-machines/destinations.md) |
| CodexConnection: discover and submit | `CodexConnection` | [destinations](state-machines/destinations.md) |
| AppServer.converse | `AppServer` | [destinations](state-machines/destinations.md) |
| AppServerSession | `AppServerSession` | [destinations](state-machines/destinations.md) |
| SendOverlay notice animation | `SendOverlay` | [destinations](state-machines/destinations.md) |
| QueueWatch | `QueueWatch`, `QueuedLine`, `RolloutEnd` | [codex-queue-and-antigravity](state-machines/codex-queue-and-antigravity.md) |
| Send's queue watch: queueWatches and Don't send | `ScreenshotRequests` | [codex-queue-and-antigravity](state-machines/codex-queue-and-antigravity.md) |
| AntigravityConnection listing and LastRead | `AntigravityConnection`, `AntigravityServer` | [codex-queue-and-antigravity](state-machines/codex-queue-and-antigravity.md) |
| AntigravityConnection: submit and turn | `AntigravityConnection`, `AntigravityServer` | [codex-queue-and-antigravity](state-machines/codex-queue-and-antigravity.md) |
| Record.Status | `ScreenshotRequests`, `Record` | [requests-and-replies](state-machines/requests-and-replies.md) |
| SendGrace | `SendGrace` | [requests-and-replies](state-machines/requests-and-replies.md) |
| Send bookkeeping | `ScreenshotRequests`, `AppDelegate` | [requests-and-replies](state-machines/requests-and-replies.md) |
| Reply.Stage | `Reply` | [requests-and-replies](state-machines/requests-and-replies.md) |
| Reply import pipeline | `ScreenshotRequests` | [requests-and-replies](state-machines/requests-and-replies.md) |
| A comment delivery | `CommentDeliveries`, `HeldChanges`, `CommentTurnWatch` | [live-comments](state-machines/live-comments.md) |
| A tagged comment's refusal | `CommentDeliveries`, `Refusal` | [live-comments](state-machines/live-comments.md) |
| Clearing and cleanup | `ScreenshotRequests` | [screenshots-folder](state-machines/screenshots-folder.md) |
| Admission limit | `ScreenshotRequests` | [screenshots-folder](state-machines/screenshots-folder.md) |
| FolderWrites pending adds | `FolderWrites` | [screenshots-folder](state-machines/screenshots-folder.md) |
| FolderWrites held-back reports | `FolderWrites` | [screenshots-folder](state-machines/screenshots-folder.md) |
| FolderWrites moves to and from the Trash | `FolderWrites` | [trash-moves](state-machines/trash-moves.md) |
| ScreenshotWatcher | `ScreenshotWatcher` | [screenshots-folder](state-machines/screenshots-folder.md) |
| Thumbnailer | `Thumbnailer` | [screenshots-folder](state-machines/screenshots-folder.md) |
| CaptureOrigin | `CaptureOrigin` | [screenshots-folder](state-machines/screenshots-folder.md) |
| ReplyCommand and ReplyProtocol | `ReplyCommand`, `ReplyProtocol` | [screenshots-folder](state-machines/screenshots-folder.md) |
| SetupWindowController | `SetupWindowController` | [setup](state-machines/setup.md) |
| SetupModel | `SetupModel` | [setup](state-machines/setup.md) |
| SetupBanter | `SetupBanter` | [setup](state-machines/setup.md) |
| SetupInkPlayer and SetupInkGuide | `SetupInkPlayer`, `SetupInkGuide` | [setup](state-machines/setup.md) |
| MenuBarIntro | `MenuBarIntro` | [setup](state-machines/setup.md) |
| Accessibility.request | `Accessibility` | [setup](state-machines/setup.md) |
| ShortcutRecorderView | `ShortcutRecorderView` | [setup](state-machines/setup.md) |
| SettingsSync (explicit) and Settings | `SettingsSync`, `Settings` | [settings-and-launch](state-machines/settings-and-launch.md) |
| Apple screencapture reconcile | `Settings`, `AppleScreencapture` | [settings-and-launch](state-machines/settings-and-launch.md) |
| AgentPlugins | `AgentPlugins` | [agent-plugins](state-machines/agent-plugins.md) |
| AgentTools | `AgentTools` | [agent-plugins](state-machines/agent-plugins.md) |
| LoginItem | `LoginItem` | [settings-and-launch](state-machines/settings-and-launch.md) |
| Updater and the update dot | `Updater`, `AppDelegate` | [settings-and-launch](state-machines/settings-and-launch.md) |
| AppLocation | `AppLocation` | [settings-and-launch](state-machines/settings-and-launch.md) |
| Launch sequence | `AppDelegate` | [settings-and-launch](state-machines/settings-and-launch.md) |
| Hotkey press and hold pair | `AppDelegate` | [settings-and-launch](state-machines/settings-and-launch.md) |
| Stitch action | `AppDelegate` | [settings-and-launch](state-machines/settings-and-launch.md) |
| Setup Lab and Intro Lab | `SetupLabController`, `SetupLabModel`, `IntroLabController`, `IntroLabModel` | [settings-and-launch](state-machines/settings-and-launch.md) |
| HeldChord | `HeldChord` | [live-ink-inking](state-machines/live-ink-inking.md) |
| ModifierChord | `ModifierChord` | [live-ink-inking](state-machines/live-ink-inking.md) |
| LiveKeyTap | `FieldKeys`, `LiveKeyTap`, `LiveInk` | [live-ink-inking](state-machines/live-ink-inking.md) |
| LiveInk inking lifecycle | `LiveInk` | [live-ink-inking](state-machines/live-ink-inking.md) |
| LivePinPress, one press on the live screen | `LivePinPress`, `LiveInk` | [live-ink-pins](state-machines/live-ink-pins.md) |
| LivePins, the unsent and sent pins and the field's | `LivePins`, `LiveInk` | [live-ink-pins](state-machines/live-ink-pins.md) |
| LiveInkTap | `LiveInkTap` | [live-ink-inking](state-machines/live-ink-inking.md) |
| Overlay surfaces | `LiveInk`, `LiveInkOverlay` | [live-ink-surfaces-and-tours](state-machines/live-ink-surfaces-and-tours.md) |
| Menu hand-off: overMenus and LiveMenus | `LiveInk`, `LiveMenus` | [live-ink-surfaces-and-tours](state-machines/live-ink-surfaces-and-tours.md) |
| LiveEscape (explicit) and the Esc hotkey | `LiveEscape`, `LiveEscapeAfterRelease`, `LiveInk` | [live-ink-surfaces-and-tours](state-machines/live-ink-surfaces-and-tours.md) |
| FocusRun, the focus tour | `LiveInk` | [live-ink-surfaces-and-tours](state-machines/live-ink-surfaces-and-tours.md) |
| Steps tour | `LiveInk` | [live-ink-surfaces-and-tours](state-machines/live-ink-surfaces-and-tours.md) |
| LiveListening and the transcriber chain | `LiveListening`, `Microphone`, `AppleTranscriber` | [live-ink-surfaces-and-tours](state-machines/live-ink-surfaces-and-tours.md) |
| LiveWindows Tracked | `LiveWindows` | [live-ink-surfaces-and-tours](state-machines/live-ink-surfaces-and-tours.md) |
| LiveInk.setOn and the chord object | `LiveInk` | [live-ink-surfaces-and-tours](state-machines/live-ink-surfaces-and-tours.md) |
| LiveAsks | `LiveAsks`, `LiveInk` | [live-ink-asks](state-machines/live-ink-asks.md) |
| LiveInk ask glue | `LiveInk` | [live-ink-asks](state-machines/live-ink-asks.md) |
| LiveResponder | `LiveResponder` | [live-ink-asks](state-machines/live-ink-asks.md) |
| LiveResponders | `LiveResponders` | [live-ink-responders-and-notes](state-machines/live-ink-responders-and-notes.md) |
| ClaudeDriver | `ClaudeDriver` | [live-ink-responders-and-notes](state-machines/live-ink-responders-and-notes.md) |
| JSONLinesProcess | `JSONLinesProcess` | [live-ink-responders-and-notes](state-machines/live-ink-responders-and-notes.md) |
| CodexDriver and CodexRun | `CodexDriver`, `CodexRun` | [live-ink-responders-and-notes](state-machines/live-ink-responders-and-notes.md) |
| ResponderStatus | `ResponderStatus` | [live-ink-responders-and-notes](state-machines/live-ink-responders-and-notes.md) |
| CodexLogin | `CodexLogin` | [live-ink-responders-and-notes](state-machines/live-ink-responders-and-notes.md) |
| LiveNoteCards | `LiveNoteCards` | [live-ink-note-cards](state-machines/live-ink-note-cards.md) |
| NoteCardWait | `NoteCardWait` | [live-ink-note-cards](state-machines/live-ink-note-cards.md) |
| TurnWatch | `TurnWatch` | [live-ink-note-cards](state-machines/live-ink-note-cards.md) |
| NoteCardGroups | `NoteCardGroups` | [live-ink-note-cards](state-machines/live-ink-note-cards.md) |
| RolloutTurns and CodexTurns | `RolloutTurns`, `CodexTurns` | [live-ink-note-cards](state-machines/live-ink-note-cards.md) |
| LiveNotePopover | `LiveNotePopover` | [live-ink-responders-and-notes](state-machines/live-ink-responders-and-notes.md) |

The findings and the issues they group into are in
[findings](state-machines/findings.md), [plausible findings](state-machines/plausible-findings-run-to-toolbar.md), [more plausible findings](state-machines/plausible-findings-requests-to-live-ink.md) and [issues](state-machines/issues.md).
