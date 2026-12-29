# Shortcut and capture

- The recent-stack shortcut is either a Carbon hotkey (`HotKey.swift`, no permission needed)
  or a modifier double tap (`ModifierTap.swift`, `"double-rshift"`), which watches key events with
  NSEvent monitors. Up to macOS 27.2 those need the app trusted for Accessibility. From 27.3 the
  modifier keys arrive without it and letters don't, so `KeyQuiet` keeps quick capitals from
  counting as a double tap: no key may have gone down for about a second before the first tap, or
  between the taps. With the whole permission `ModifierTap` hears the letters and `KeyQuiet` is off.
  Both fire the stack on the press and `hold` when the key stays down 0.4 s, so a held tap opens the
  stack and then lifts the newest card out of it. `RegisterEventHotKey` answers success for a combination macOS
  or another app already uses, so only the keys
  firing prove a combination works, which is what setup's try shows.
  When the press closed an open stack, the hold brings it back
  (a presentation during the slide-out reuses the cards, which turn around) and lifts the card
  that was focused, or the newest. `annotateOnCapture` sends a new capture straight to
  `annotate` instead of `show`.
- Apple's Cmd+Shift+3/4/5 still capture. The app only watches the folder. Do not register
  those hotkeys.
- With `annotateOnCapture` on, a capture flies into the editor from the rect it was taken from
  (`CaptureOrigin.swift`). macOS records the rect and kind in the file's metadata
  (`kMDItemScreenCaptureGlobalRect`, `kMDItemScreenCaptureType`), set before the file takes its
  final name, and Vignette takes it from there first (`CaptureRect.recorded`). On one Mac macOS stopped writing it for weeks,
  so a poll of the mouse button stays as the fallback. A capture whose rect is not found flies from
  its card. The presentation is pinned to the screen holding the rect's centre, and the flight starts in
  `Look.screen`, which has no corners, shadow, ring or matte, so its first frame matches the pixels
  beneath. `ThumbnailController.annotate(_:from:)` waits for the screen-size decode before the run
  starts: a new capture has no picture cached, and a flight with none is invisible in that look. `[origin]` lines say what was found, and `[annotate] from capture` says the flight used
  it. The `capture_origin`
  scenario drives it with `screencapture -i`. Once the rect is found, `CaptureOrigin` also reads
  which apps' windows the capture showed (`CaptureRect.owners`) and keeps them for Send, which
  takes them once for that file within 30 s (`windows(of:)`, `docs/rules/send-start.md`).
  With `sendCaptureApps` on, a new image the person took keeps the names of the apps it shows on its
  file, as an extended attribute (`CaptureApps`). Writing it changes neither the file's bytes nor its
  modification date, so the watcher's index does not see a change.
- The status item has an autosave name and a seeded preferred position. Without them, a crowded
  menu bar on a notch Mac puts the new icon under the notch and it never appears. Opening Vignette
  again, from Finder or Spotlight, opens Settings (`applicationShouldHandleReopen`), or brings setup
  forward while it is up; with the icon hidden it is the way back. A `vignette://` URL is not a
  reopen, so a script's commands never open the window.
- Files named `*-annotated.png` are outputs and are ignored by the watcher. `Stitch *.png`
  outputs are not ignored on purpose: they arrive like a capture, which is what carries a stitch into
  the annotator when `annotateOnCapture` is on. The watcher takes png, jpg, jpeg, and heic images
  and mov recordings (`ScreenshotWatcher.candidateExtensions`), reports removals to the stack
  (`[watcher] removed`), waits for a new file to decode before reporting it (a recording, until
  AVFoundation can read its video track), and gives up on one that never does after
  ten seconds (`[watcher] error never-stable`); the next folder event or stack open picks it up.
  Wake from sleep rescans the folder. The watcher keeps an index of the folder (name and
  modification date, from one bulk listing) so opening the stack and finding the newest screenshot
  never list the folder on the main thread. A screenshot is identified by its `ScreenshotKey`: its
  path as the watch folder spells it. Every store that keeps something about
  a screenshot takes a key, and the drawing's file name is a hash of the key's path
  (`docs/adr/0019-a-screenshot-is-its-watch-folder-key.md`).
  The same listing asks for each file's inode and size. A name that left the index and a name that
  entered it, with one inode, size and modification date between them, are one file renamed
  (`ScreenshotWatcher.renames`, `onRenamed`): its card, drawing, selection, queued place, notices
  and open editor move to the new key (`FolderWrites.renamed`, `ThumbnailController.rename`,
  `Drawings.rename`), and so do the request and reply records that name it
  (`ScreenshotRequests.renamed`). Nothing reports it as a removal or a capture. A file renamed to a
  name every listing hides, an agent reply's with no record, leaves as a removal. A pairing that is not one to
  one, a name with an undelivered arrival, or a folder that went missing falls back to a removal
  and an arrival. A rename seen only by a listing older than the app's last write waits for a
  newer listing, as a removal does. Every stack open asks for a rescan, which is how the
  index catches a file changed in place. The first listing runs on the watcher's queue and launch
  waits for it half a second: macOS holds the first read of a folder it protects (the Desktop,
  Documents, Downloads) until the user answers its prompt, and done on the main thread that read
  held the whole launch for as long as the prompt was up.
  When every read of the folder for `ui.unreadableFolderSeconds` (5 s) has failed, the menu bar menu lists the
  failure, greyed, since there is nothing to click. A missing folder reads Can't Find Your
  Screenshots Folder, and any other failure Can't Read Your Screenshots Folder Yet. A refusal shows
  Allow Access to Your Screenshots… at once. The wait keeps a slow read or a volume still mounting
  from showing a warning. The
  `[recent]` answer is `error unreadable-folder` with the reason. `[watcher] start` logs the
  watcher's creation, and `[watcher] watching` logs an open that worked. A folder that was there but unreadable is indexed silently by
  the first listing that works, so a grant does not report every file in it as a new capture; a
  missing folder is indexed as empty, and when it appears, as a volume mounts, the files dated
  before it was found missing are indexed silently and only newer ones are reported. A first launch whose folder is inside the Desktop, Documents,
  Downloads, iCloud Drive (`~/Library/Mobile Documents`), a provider's folder under
  `~/Library/CloudStorage` or `/Volumes` (`ScreenshotWatcher.protectedArea`) makes no watcher until
  setup's Allow…, its Continue or its closing (`watcherWaitsForSetup`), so macOS's prompt comes up
  under a row that says why. Setup reopened on live ink's permissions after Screen Recording's Quit
  & Reopen (`SetupWindowController.reopensOnLiveInk`) comes after the welcome page, which has
  already asked, so that launch starts the watcher at once, and a capture taken on that page gets
  its card. `recentShots` answers empty with no watcher, so nothing reads the folder before then.
- With Copy to Clipboard on, the watcher prepares the original image bytes as it checks the file.
  It hands those bytes to the main thread only if the file identity still matches.
  The main thread decides whether to copy the file.
- The main thread never reads a file that iCloud Drive has taken off the Mac. With Optimize Mac
  Storage on, an old file in an iCloud Desktop or Documents folder is a placeholder
  (`SF_DATALESS`), and any read of it, ImageIO's header or AVFoundation's asset, downloads all of
  it and waits. The listing, `lstat`, resource
  values and extended attributes do not download. `Thumbnailer.lookUp` is what the main thread
  asks: `.notDownloaded` for a placeholder, and the card takes the kept shape or the screen's, with
  iCloud's thumbnail from Quick Look, which does not download (`Thumbnailer.loadCard`). A
  placeholder screenshot is downloaded in the background (`Thumbnailer.download`), because the
  editor reads the file on the main thread when it opens; a recording is not downloaded, and its
  badge shows no length. Two things wait on the main thread for a
  placeholder's download: opening it in the editor before the background download ends, when no exact
  header of it is kept (`Thumbnailer.pixels(of:)`), and Copy or Stitch of a placeholder with a stored drawing
  (`Drawings.current`). Copy also waits when the first card is a placeholder with no drawing
  (`Clipboard.copy`).
- A screen recording is a `Screenshot` whose `kind` is `.recording`, read from the `.mov`
  extension alone (`Screenshot.recordingExtensions`). Each
  action names the kinds it takes (`ShotAction.kinds`, images only unless it says otherwise), and
  `unavailableReason(for:)` is the one test: the strip greys a row that cannot take every selected
  card, its key beeps, and its URL answers `unsupported-type`. An action never runs on the part of
  a selection it can take. A click on a
  recording opens it in the app macOS opens movies with. A recording never reaches the annotator,
  so `annotateOnCapture`, the hold, and Draw on Newest Screenshot pass over it. Copy puts a recording
  on the pasteboard as its file URL and path, never its frames. Stitch takes its first frame, which
  is what its card shows (`Thumbnailer.posterFrame`, off the main thread).
