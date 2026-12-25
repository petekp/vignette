# Setup, settings and launch: settings and launch

This file continues [Setup, settings and launch: setup](setup.md), which has the area's introduction and terms.

### SettingsSync (explicit) and Settings (shell)

Owner: `SettingsSync.swift` (reducer), `Settings.swift` (timers, watchers, `data`). Tests: `SettingsSyncRandomTests.testRandomSequencesKeepTheInvariants`; in `SettingsSyncTests`, `testAnUpdateMadeDuringAWritesTakeInIsInThatWrite`, `testWriteComesAfterTheDelayAndItsOwnEchoAppliesNothing`, `testAFileThatDoesNotParseKeepsTheSettingsAndTheNextWriteReplacesIt`, `testNothingIsWrittenWhileReadOnlyButFileEditsStillArrive`, `testAFileFromANewerVersionMakesTheAppReadOnlyMidRun`, `testAFlushTakesInAPendingFileEditBeforeItWrites`, `testAFolderThatCannotBeWrittenKeepsTheWriteFailedUntilAWriteGoesThrough`.

Keeps `settings.json` and the app's settings in step. The reducer decides; `Settings` runs the timers, the file watchers and the disk reads.

**States**

- Reducer: `syncedBytes` and `syncedData` (what the file and app last agreed on), `writing` (a write awaiting `wrote`), `changedSinceFlush`, `readOnly` (never cleared), `lastWriteFailed` (from a failed `wrote` until a later one succeeds; `Settings` publishes it for the General tab's warning).
- Shell: `writeWork` and `reloadWork` (`DispatchWorkItem`s), `directorySource`, `fileSource`, `hold: EventHold`.

**Transitions**

| State | Event | Next state | Effects |
|---|---|---|---|
| any | `appChanged` (from `update`, `restoreAppleDefaults`, `followAppleLocation`) | `changedSinceFlush = true` | `scheduleWrite(0.3)` |
| any | `fileChanged` (directory or file watcher) | — | `scheduleReload(0.15)` |
| any | `reloadDue(file, app)` | — | `takeIn` |
| any | `writeDue(file, app)` | — | `takeIn`, then `writeAppData`; the `appData` answer writes |
| any | `flush(file, app)` | — | `takeIn`, then `writeAppData` |
| `!changedSinceFlush` | `quit` | — | — |
| `changedSinceFlush` | `quit` | — | `cancelWrite`, `readFileAndFlush` |
| not read-only | `appData(d)` | `writing` set | `write(raw)`, answered by `wrote` |
| `writing` | `wrote(raw, failure)` | `lastWriteFailed = failure != nil`; when it succeeded, `syncedBytes` and `syncedData` set | a failure logs `error write-failed` |
| read-only | `appData(d)` | — | refused: no write |

`takeIn`:

- No-op when the file read failed or equals `syncedBytes`.
- `.invalid` logs and keeps the app's settings.
- `.loaded` validates, three-way merges when `syncedData != app` (the file wins a double change and logs it), emits `apply(next, "file")`, and stamps a pre-version file.

Effects: `log`, `apply`, `write`, `writeAppData`, `readFileAndFlush`, `scheduleWrite`, `cancelWrite`, `scheduleReload`.

Bootstrap (`Settings.bootstrap`, `SettingsFile.swift`): `loaded` (a failed fill-in write sets `lastWriteFailed`); `missing` (create it, or read-only); `unreadable` (leave it, use defaults, read-only); `invalid` (move aside, use defaults, or read-only; a failed write of defaults sets `lastWriteFailed`). A newer file is read-only. Tests: `testAFailedFillInWriteIsLoggedAndMarksTheWriteFailed`, `testInvalidFileIsSetAsideNotOverwritten`, `testAFileThatCannotBeReadIsLeftAloneAndTheLaunchIsReadOnly`, `testNewerVersionIsReadOnly`.

**Invariants**

- Nothing is written while read-only; no value is clamped silently; a conflict is logged for exactly the keys both sides changed; every edit survives or loses to a logged file conflict. Checked by: `SettingsSyncRandomTests.testRandomSequencesKeepTheInvariants`.
- A failed `write` is logged and a later reload keeps the app's change. Checked by: `testAFailedWriteIsLoggedAndALaterReloadKeepsTheAppsChange`.
- The directory watch survives the folder being replaced. Checked by: nothing; `directorySource` is made once with mask `.write` (`Settings.swift`) ([setup-15](plausible-findings-requests-to-live-ink.md#setup-15)).

**Late and concurrent answers**

- Reload and write read the file when the timer fires, not when it is set: `sendReadingFile`, `Settings.swift`.
- A write first takes in a pending hand edit (the `writeDue` case). Checked by: `testAFlushTakesInAPendingFileEditBeforeItWrites`.
- `onChange` calling `update` during `apply` is held by `EventHold`, and the write uses the data afterwards: `Settings.swift`. Checked by: `testAnUpdateMadeDuringAWritesTakeInIsInThatWrite`.
- The app's own write echoing back as `fileChanged` is a no-op because the bytes are equal. Checked by: `testWriteComesAfterTheDelayAndItsOwnEchoAppliesNothing`.
- A half-written file logs `settings-invalid` and keeps the settings. Checked by: `testAFileThatDoesNotParseKeepsTheSettingsAndTheNextWriteReplacesIt`.
- An atomic write replaces the inode, so `watchFile()` re-arms: `Settings.swift`.

### Apple screencapture reconcile (implicit)

Owner: `Settings.swift` (`handBackAppleThumbnail`, `reconcileApple`, `followAppleLocation`, `pushToApple`), `AppleScreencapture.Observer`. Tests: none.

Keeps Apple's `com.apple.screencapture` defaults the way Vignette needs them: its floating thumbnail off while Vignette runs, its save location followed.

**States**: `data.appleThumbnail`, `data.screenshotsFolder`, `data.appleOriginal`; Apple's `show-thumbnail`, `location` and `target`; the published `appleTarget`; observers `appleLocation` and `appleTargetObserver`.

**Transitions**

| State | Event | Next state | Effects |
|---|---|---|---|
| launch | `reconcileApple()` (`AppDelegate.swift`, before the watcher) | — | `show-thumbnail` forced to `data.appleThumbnail`; `followAppleLocation()` once; observers installed for `location` and `target` |
| running | Apple's `location` changes (KVO, async to main) | `screenshotsFolder` follows | `followAppleLocation` re-reads Apple's value; no-op when it equals `data.screenshotsFolder` (`samePath`) |
| running | Apple's `show-thumbnail` turned on | unchanged | no observer, so it stays on until the next launch ([setup-9](plausible-findings-requests-to-live-ink.md#setup-9)) |
| running | a Vignette setting changes (`apply` with `pushApple`) | — | `pushToApple` writes only changed keys |
| quit | `handBackAppleThumbnail()` (`AppDelegate.swift`) | — | `show-thumbnail = true` only when Vignette had it off, Apple showed it before, and no other instance of this bundle id runs |

**Invariants**

- Apple's thumbnail is off while Vignette runs. Checked by: only at launch (`Settings.swift`) ([setup-9](plausible-findings-requests-to-live-ink.md#setup-9)).
- Vignette's own write to `location` coming back is ignored. Checked by: `samePath` in `followAppleLocation`.

**Late and concurrent answers**

- Two quick `location` writes both resolve against the latest value, because `followAppleLocation` re-reads Apple's current value.
- Hand-back is skipped when a newer instance exists, guard at `AppDelegate.swift`. The newer launch turns the thumbnail off again.
- A force quit (3 s after `replaceOlderInstances`, `AppDelegate.swift`) skips `willTerminate`, so the setting stays off, which the next launch expects.
- Between a Sparkle quit and the relaunch, no second instance exists, so hand-back turns Apple's thumbnail on until the new launch reconciles. A capture in that gap is held by Apple for about 5.6 s. This is by design.

### LoginItem (implicit)

Owner: `LoginItem.swift`. Tests: none.

Registers Vignette as a login item. The state is `SMAppService.mainApp.status` plus `loginItemRegisteredPath` in `Identity.defaults`.

**Transitions**

| State | Event | Next state | Effects |
|---|---|---|---|
| macOS agrees with the setting | `apply(enabled)` | — | skipped |
| macOS disagrees | `apply(enabled)` | registered or not | logs errors; a test launch changes nothing |
| `.notRegistered` or `.notFound` and the registered path is this copy | launch (`AppDelegate.swift`) | `launchAtLogin` off | `removedByPerson` |
| setup unasked | launch | — | the item is left alone; setup's `record` calls `applyLoginItem()` |

**Invariants**

- A login item the person removed is not registered again. Checked by: `removedByPerson`, applied at `AppDelegate.swift`.

**Late and concurrent answers**

- Registration waits for the menu bar intro: `loginItemAfterIntro` (see [MenuBarIntro](setup.md#menubarintro-implicit)).

### Updater and the update dot (implicit)

Owner: `Updater.swift` (`waiting`), `AppDelegate+StatusIcon.swift` (`statusDot`). Tests: none.

Shows a dot on the status item when Sparkle finds an update on a scheduled check, yellow instead while the folder can't be read.

**States**: `waiting`, `statusItem` and whether the folder reads (`folderUnreadable`), read together each time `showStatusDot` runs.

**Transitions**

| State | Event | Next state | Effects |
|---|---|---|---|
| any | `standardUserDriverWillHandleShowingUpdate`, scheduled and not user-initiated, Sparkle not showing it itself | `waiting` set | `showStatusDot` |
| waiting | `...DidReceiveUserAttention` or `...WillFinishUpdateSession` | `waiting` cleared | dot removed unless `folderUnreadable` |
| any | `onReadState`, grace timer, new watcher, tweak change | — | `folderReadChanged`: `showStatusDot`; a failure under the grace sets the timer |
| waiting, no status item | `showStatusDot` | — | `statusDot.badge = nil` |
| any, test launch | startup | — | no updater unless `VIGNETTE_FEED` is set |

**Invariants**

- An update that waits always has somewhere to show. Checked by: nothing. Hiding the icon leaves `waiting` set until Sparkle's next scheduled check, which then shows its own window because `hasStatusItem` is false.

**Late and concurrent answers**

- None found.

### AppLocation (explicit, linear)

Owner: `AppLocation.swift`. Tests: none.

Runs from `main` before settings exist, when the app starts from a disk image.

**Transitions**

| State | Event | Next state | Effects |
|---|---|---|---|
| not on a disk image and not translocated | launch | — | returns |
| an installed copy has a newer `CFBundleVersion` | launch | exits | opens the installed copy, ejects the image |
| otherwise | launch | alert | offer to move |
| alert | Quit | exits | — |
| alert | Move | exits | copy to a staging folder, clear quarantine, trash an older copy, move into place, reopen as a new instance (waits up to 10 s) |
| Move | the final move throws | exits with code 1 | failure alert; the older copy is already in the Trash ([setup-13](plausible-findings-requests-to-live-ink.md#setup-13)) |
| moved copy running | launch | — | ejects the image, 10 retries 0.5 s apart |

**Invariants**

- The installed app survives a failed move. Checked by: nothing; the older copy is trashed before the move (`AppLocation.swift`) ([setup-13](plausible-findings-requests-to-live-ink.md#setup-13)).

**Late and concurrent answers**

- None found.

### Launch sequence (implicit, ordered)

Owner: `AppDelegate.swift`; `LaunchGate` in `Commands.swift` holds early URLs. Tests: in `CommandsTests`, `testLaunchGateHoldsCommandsUntilItOpensAndRunsThemInArrivalOrder`, for the gate alone.

The order of `applicationDidFinishLaunching`. Order that matters:

1. `replaceOlderInstances` first; its result goes to `startRequests(clearingUnsent: !replacing)`.
2. `AppLocation.ejectDiskImageIfAsked`, `AgentTools.start`, `updateStatusItem`, `startUpdater`.
3. `reconcileApple`, before the watcher.
4. `Leftovers`, `startDrawings`, `startRequests`.
5. `watcherWaitsForSetup`, decided from `setupWindow.asksForFolder` (`isUnasked` and not `reopensOnLiveInk`) and a protected watch folder; `startWatching` unless waiting.
6. `registerHotKey`, `liveInk.setOn`.
7. `settings.onChange` is assigned, so changes made earlier, including `followAppleLocation` at launch, never reach `settingsChanged`.
8. Either `setupWindow.show`, or the login item plus `startAgentPlugin` and `offerLiveInk`.
9. `sessions.refreshKeptLists`, then `[app] ready`, then `launchGate.open()` last.

**Transitions**

| State | Event | Next state | Effects |
|---|---|---|---|
| `watcherWaitsForSetup` | first launch, protected folder | — | no watcher until setup's Allow…, Continue or close; `askForFolder` is the only place that clears it |
| `watcherWaitsForSetup` false | `settingsChanged` with a folder in a protected area (`ScreenshotWatcher.protectedArea`) | watcher started | macOS's prompt appears with no row in setup to explain it ([setup-14](plausible-findings-requests-to-live-ink.md#setup-14)) |
| gate closed | `application(_:open:)` | command held | logs `[url]` |
| gate closed | `launchGate.open()`, after `[app] ready` | gate open | held commands run in arrival order, each logging `[url] waited for setup`; one arriving meanwhile goes behind them |
| gate open | `application(_:open:)` | — | command runs at once |

**Invariants**

- No URL command runs before launch has wired what it runs on. Checked by: `launchGate.open()` being the last line of `applicationDidFinishLaunching`; the gate's order by its test.
- A first launch with a protected folder starts no watcher until setup asks. Checked by: `watcherWaitsForSetup`, cleared only in `askForFolder` (`AppDelegate.swift`); a later folder change bypasses it ([setup-14](plausible-findings-requests-to-live-ink.md#setup-14)).

**Late and concurrent answers**

- A URL the app delegate gets before `applicationDidFinishLaunching` returns waits in `LaunchGate`. Apple documents that `application(_:openFile:)` precedes `applicationDidFinishLaunching` on a launch that opens a file. Its page for `application(_:open:)` states no order, and the order for a URL has not been observed.

### Hotkey press and hold pair (implicit)

Owner: `AppDelegate.swift`. Tests: none.

`fire` records `pressDismissed` and `holdTarget` on each press; `hold` reads them. `ModifierTap` and `HotKey` guarantee that a hold follows its own `fire`. A hold whose `holdTarget` was trashed since goes to `annotate([shot])`, which `thumbnail.annotate` is expected to refuse. That refusal belongs to the run area and was not traced here.

### Stitch action (implicit)

Owner: `AppDelegate+Stitch.swift`, `FolderWrites.writeStitch`. Tests: `FolderWritesStitchTests`.

A stitch request composes off the main thread, then `finishStitch` runs on main: it names the file from the clock to the second, writes it under a free name, fills the clipboard, and calls `thumbnail.stitched` or `showCopied`.

**Transitions**

| State | Event | Next state | Effects |
|---|---|---|---|
| composing | pieces gone | — | `ThumbnailController.stitched` returns false (`ThumbnailController.swift`); `showCopied` is used |
| composing | two stitches finish in the same second | two files | **(fixed)** `writeStitch` asks `Commands.destination` for a free name, so the second gets a counter, and writes with `.withoutOverwriting` ([setup-8](plausible-findings-requests-to-live-ink.md#setup-8)) |

**Invariants**

- Each stitch gets its own file. Checked by: `FolderWritesStitchTests.testAStitchWhoseNameIsTakenGetsACounterAndLeavesTheFirstAlone` ([setup-8](plausible-findings-requests-to-live-ink.md#setup-8)).

### Setup Lab and Intro Lab (debug)

Owner: `SetupLab.swift`, `IntroLab.swift`. Tests: none.

Debug windows that run setup and the intro without recording anything. A Setup Lab `Run` holds one controller each, with `closing`, `current` and `replaced`. Its `answerLater` guard compares the override with the value it was asked from (`SetupLab.swift`). The Intro Lab uses a stand-in window with 0.4 s and 0.6 s delays. Both share the app's single `MenuBarIntro`, so they can meet its second-play case ([setup-7](plausible-findings-requests-to-live-ink.md#setup-7)).
