# Settings

- `~/.config/vignette/settings.json` holds per-machine settings (`SettingsData` defines the keys).
  Its `ui` section (`UITweaks`) holds the layout, style, timing, flight, and backdrop numbers, and its
  defaults are the tuned UI, so a fresh install renders the same. The file holds only the `ui`
  values that differ from the defaults (`UITweaks.differencesOnly`), so a default tuned in a later
  build reaches every install. `open -g vignette://tweaks`
  edits them live (needs `debug`). A number stays in code when changing it would mean changing the
  code around it, or when it is a fraction of something rather than a size. `MarkStyle` and `TextStyle`
  are passed to what draws, not read from a global, so a rendering off the main thread keeps the values it started with. A change to a tweak
  reaches what is on screen through `applyTweaks` on `ThumbnailController`, `AnnotationController`
  and `LiveInk`, which `AppDelegate.settingsChanged` calls; a new place that draws marks needs the
  same. What a user would tune belongs in `UITweaks`,
  with an entry in `TweakCatalog`, which gives it its row in the tweak panel and its safety range
  (`UITweaks.bounds` is made from it); when in doubt, put it there. The panel's slider rounds to the tweak's step in its own binding (`NumberControl` in `DebugPanel.swift`): given to `Slider` as its `step`, it draws a tick mark at every step, 200 of them from 0 to 2 in steps of 0.01. A tweak goes in the group whose
  file is named as its `TweakCatalog` file is (`UITweaks+Stack.swift` beside `TweakCatalog+Stack.swift`). Editing the file is a supported way to
  change settings; the app reloads it within a second. It is the user's real config: never test
  against it. `VIGNETTE_SETTINGS=<path>` in the environment
  (`open -g --env VIGNETTE_SETTINGS=/tmp/x/settings.json <app>`) points a launch at another file,
  and the launch line names it. It also moves Apple's screenshot defaults to
  `<bundle id>.screencapture`, a domain macOS never reads, so a test launch neither takes nor moves
  the user's save location. Vignette follows that domain's `location`, so write it before a launch
  that should watch a scratch folder: `defaults write <bundle id>.screencapture location <folder>`. The tweak panel writes to whichever file the instance was launched
  with, so copy the real file over the scratch copy before a test round and, before relaunching the
  real build, merge back any `ui` keys that changed (`[settings] wrote ui.…` in the log lists them).
- Every literal of how comments look is a Comments tweak (`UITweaks.Editor`, the Comments section of
  the panel). The person's pins are the exception: they take live ink's ice and
  deep blue (`ui.inkGelLight`, `ui.inkGelDeep`), so a comment and live ink are the same blue. A font is a macOS text style named by the tweak
  (`UITweaks.textStyleNames`) at a weight, so it follows the system's text size. What stays in code is AppKit's own (the popover's
  material, the system label colours, the spinner), the popover's outline apart from its corner and arrow, the brands' colours, the shader's
  constants, and timings tied to another motion (the row fade shares the fold's spring, the hover
  card's fade shares its growth). The Comments section's Comments Lab (`PinCommentsLab*.swift`) shows
  every state of the comments.
- The Annotation Studio (`AnnotationStudio*.swift`) plays one live comment on a sample page. Its rows are
  the catalog's own, picked by key (`TweakCatalog.commentTweaks`): add a tweak a live comment draws
  with to that list too. The stage draws what one moment looks like and keeps no time, so everything
  on it must follow from the time it is given: compute it, or run it on the stage's stopped clock
  (`clocked`). Its comment is a real live pin (`LivePinLayer`), told how it looks at each moment
  (`CommentPinLook`). The ways to finish (`CommentFinish`) play only there. A real comment still leaves
  as `LiveMarksLayer.finish` has it.
- Settings changes push to Apple's `com.apple.screencapture` defaults (location, show-thumbnail,
  disable-shadow, type). Only keys that changed are written. First run is the one exception, and it
  writes one key: `show-thumbnail` goes off, because Apple's thumbnail withholds the file for about
  5.6 seconds and `copyOnCapture` fills the
  clipboard when the watcher reports the file, so with both on a Cmd+V inside that gap pastes what
  was there before. Installing Vignette is choosing what happens after a capture, so that is not a
  question the setup window asks and there is no toggle for it; `appleOriginal`, captured in the
  same turn, is the way back. Vignette replaces the thumbnail only while it runs: quitting puts
  `show-thumbnail` back on when Apple showed it before Vignette (`Settings.handBackAppleThumbnail`),
  unless a newer launch of the same bundle id is replacing this one, and `Settings.reconcileApple()`
  turns it off again at the next launch, before the watcher. The save location runs the other way:
  Vignette follows macOS's. The reconcile is silent; the Screenshots tab
  says under "After a screenshot" that Vignette replaces the thumbnail while it runs. It has no
  Restore button: the folder, format and shadow above it are macOS's own settings, and quitting
  already hands the thumbnail back. `vignette://restore-apple-defaults` writes Apple's old value
  into `appleThumbnail`, which is what makes a restore survive the next launch's reconcile, and
  while that is on the tab offers Turn Off, the way back. `target` is ⌘⇧5's Save to: `file`, or `clipboard`, `mail` or `preview`, which
  leave the folder with no new screenshots. Vignette observes it and writes it only from Save to
  Folder, which the menu, setup's shortcut page and the Screenshots tab offer while it is not
  `file` (`Settings.appleTarget`); a choice the person made in ⌘⇧5 is theirs to undo.
