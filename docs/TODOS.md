# TODOs

Things decided or raised but not built. Each entry says what, why, and what it waits on.

## Product

### Marks on images larger than the screen (raised 2026-10-27)

A drawing's mark scale stops at 1 (`docs/editor/drawing.md`, Size), so a stitch, or a capture
from a display larger than the annotator's, gets a full capture's marks. A model that resizes it
then sees a note's text under the 16 px floor: on a 5K display a full capture's note reaches it at
about 10 px. Letting the floor raise the scale above 1 would fix that, and would change how big a
full capture's marks are on a large display. Waits on Pete's call.

### Vignette without the agent features (raised 2026-09-26)

After the first public release (decided 2026-09-29): it is a new setting that reaches the editor's
bar, setup and the stack, and nothing in the release depends on it.

Pete wants an option to leave out the agent features altogether and use Vignette only as a
replacement for macOS's screenshot thumbnail. With it on, nothing about agents would show: Send,
Reply, the target menu and the message box in the editor's bar, the Agents tab, setup's skill page,
and the "From <Name>" tab on a pushed card. Vignette would also stop asking herdr and Codex for
sessions, which today happens at launch, on a capture and when the stack opens. Open: where the
switch lives (setup, Settings, or both), and whether `vignette://add` and the skill still work
while it is on.

### The annotator's redesign: agent controls and comments (raised 2026-09-24)

Pete wants Send to be first-class and Done to stop being ambiguous, and proposed comments pinned to
the image, as in Figma, that agents leave and answer too. Part of it is built: Copy in place of
Done on Return, a message field, Send on Cmd+Return with a target beside it, Reply on an
agent's card, and comments pinned to the image as pins
(`docs/rules/pins.md`), which open in a popover. What is left: the tools in a rail on the left, and
session tabs in place of the single target. In the design, the Comment tool leads the rail and is selected when the editor opens, with Select,
Rectangle, Arrow and Text below it. The first five sessions of the target's menu get tabs, and a last
tab opens the rest. A tab shows its agent's logo and the start of its name, with the full name on
hover, and the selected tab keeps its full name. The rail takes its width from
the image's room, so check how much smaller the image gets.
It is paused until Pete picks it up again, and it would change the recordings.

### The stitch layout (raised 2026-09-27)

`docs/stitch-layout-2026-09-27.md` proposes three changes: size a stitch for Claude Code on current
models, lay the pieces out in rows that wrap in reading order, and warn when a stitch would make text
too small for the model to read. It waits on Pete's decision. The warning's wording needs his
approval, and the 10 px threshold should first be checked by pasting a few stitches into Claude Code.

### A glint around a new thumbnail (raised 2026-09-26)

Pete wants a new thumbnail to arrive with a glint: a highlight that travels around the image's
border, with a faint bloom around it. Like every animation it goes through `Settings.motionUI`, so
motion 0 and Reduce Motion show none. Open: whether it plays only on a capture's thumbnail or also
on a card that arrives in an open stack, such as an agent's push or reply; how many laps it runs;
and which of its numbers become `ui` tweaks.

### Sound effects (raised 2026-09-26)

Pete wants sound effects, with settings to turn them on and off. Open: which moments get a sound
(a capture landing, a copy, a send, an agent's reply arriving, a stitch); one switch for all of them
or one per sound; system sounds or Vignette's own; and whether they follow macOS's "Play user
interface sound effects" setting.

### A more fluid session menu (raised 2026-10-03)

Pete wants the toolbar's session menu, "Send to", to open with motion. Today it appears in one
frame, which jars against the target button's own springs. The menu is AppKit's `NSMenu`
(`AnnotatorToolbar.showTargetMenu`), because SwiftUI's `Menu` cannot be opened from a key, and
`NSMenu` draws itself with no way to animate its opening. A menu that grows out of the target would
be Vignette's own panel. It would then have to do what `NSMenu` does now: arrow keys, Return, Esc,
type-to-select, closing on a click outside, and VoiceOver. Open: whether that is worth giving up the
system menu, and how it opens: growing from the target, sliding down from it, or fading in.

### Live ink asks about what changes over time (raised 2026-10-18)

An ask sends one capture, taken as the last pin is placed, so live ink cannot show an agent a
glitch that has already gone, a change between two pins, or motion. An area of investigation:
how to capture frames (one per pin, a replay buffer, or frames while the chord is held), how to
send them as a stitch with the words as text, and how to crop each frame.
`docs/live-ink-over-time-2026-10-18.md` has the scenarios and the open questions. It waits on Pete
picking it up.

## Fixes

### Closing a deleted card's gap off the main thread (raised 2026-12-24)

SwiftUI draws the cards that close a gap on the main thread, so other work there can make one of their
frames late. `docs/column-close-plan-2026-12-24.md` plans moving that motion to Core Animation. It waits
on the `[peel]` lines of Pete's log from a build with ADR 0045, which say whether late frames still come
while the cards can be seen to move.

### A failed read rule goes unsaid (raised 2026-10-02)

Turning Claude Code on, in setup or the Agents tab, also adds the permission that lets it open sent
drawings (`ClaudeReadRule`), and turning it off removes it. When that fails, only the log says why:
`AppDelegate.turnOnAgents`, `AppDelegate.removeAgentPlugin` and `SetupWindow.swift` drop the reason
that `ClaudeReadRule.apply` returns. The permission's own switch in the Agents tab does show it.
`ClaudeReadRule.read` also takes a settings.json it cannot open for a missing one, so adding the
rule can replace the person's settings with the rule alone. The fix: treat only a missing file as
empty settings, and show the reason under the agent's switch.

### Apple's original values after a crash and a deleted settings.json (raised 2026-09-30)

A launch that finds no settings.json records `appleOriginal` from macOS's current screenshot
settings. Vignette hands Apple's thumbnail back when it quits, so that record is right unless the
last run crashed or was force quit, which leaves the thumbnail off. Then Restore would leave it off.
The fix: keep a second copy of `appleOriginal` in the app's own defaults, and read it when
settings.json is missing. Rare, and macOS's ⌘⇧5 Options menu still turns the thumbnail back on.

### A pin's outline off its place after a pinch (measured 2026-12-07)

After a pinch with the pointer moving, an area pin's outline sometimes rested 3 to 12 px from its
place, in a 2x recording, for about a second. It showed in 8 of 17 such takes in the VM, 2 of them
after the zoom's springs moved to live ink's clock, and in none with the pointer still. The cause is
not known. The pin gel has changed since, so record those takes again first.

## Site and media

### A drop in the trailer's camera (raised 2026-09-29)

The camera drops a few pixels when the first drawing's editor appears and the zoom in on it begins.
Not yet measured. Look at the camera move toward `editor` at `editor.landed` in `beats.toml`. It is
in the cut, so `trailer.py cut` from the same take shows a fix without a new recording.

### A 3D logo with PBR materials (raised 2026-09-26)

Pete wants a 3D version of the Vignette logo, with physically based materials, on setup's welcome
page, where the app icon sits today (`SetupWindow.swift`, 96 pt). The same logo should work
elsewhere, possibly on the website with three.js, so it needs to support more than one renderer.

Recommended: one set of source files, and a renderer native to each place.

- **Source.** The mark is one filled path in `docs/logomark.svg`. Extrude and bevel it once, in
  Blender, and export a glTF binary (`.glb`) with metallic-roughness materials. Commit it beside
  one HDR environment map for the lighting and a small JSON file with the scene's numbers: camera,
  exposure, tone mapping and the idle motion. Every renderer reads those three files, so the look
  has one definition.
- **Web.** three.js loads the `.glb` with `GLTFLoader` and the map with `RGBELoader` and
  `PMREMGenerator`. The site is a static `index.html`, so three.js comes in as an ES module through
  an import map. Without WebGL, or with reduced motion, the page shows the SVG.
- **App.** RealityKit, since Apple deprecated SceneKit in 2025. RealityKit does not read glTF, so
  the `.glb` is converted to `.usdz` once and committed. `RealityView` needs macOS 15, and Vignette
  supports 14: macOS 14 keeps today's icon. The motion goes through `Settings.motionUI`, so Reduce
  Motion shows it still.
- **The risk is a mismatch.** three.js and RealityKit tone-map and light differently. The same HDR,
  the same exposure and three.js's neutral tone mapping get them close. Then compare the two side
  by side and tune the JSON, not either renderer's code.

The alternative is a video rendered in Blender, with alpha, played in both places. It gives the
richest look for the least runtime work, but it cannot turn toward the pointer. It also needs one
render per appearance, light and dark.

Open: whether the logo reacts to the pointer (which rules out the video), and whether the website
wants it in the hero or somewhere smaller.

## Tooling

### Xcode's JSON project format (raised 2026-09-21)

Xcode 27 stores the project configuration as JSON: `project.xcproj` inside the `.xcodeproj`,
in place of `project.pbxproj`. It is the default in 27.2 and readable by 27 and later. Apple's
note is "Updating your Xcode project configuration file format". The point of it is a committed
project file with readable diffs, fewer merge conflicts, and edits an agent can make.

Nothing to adopt as the repo stands. `Vignette.xcodeproj/` is gitignored and `scripts/build.sh`
regenerates it with `xcodegen generate` on every build, so the project is a build artifact.
`project.yml` is the committed source of truth and already gives all three of those things.
Changing the artifact's format would change a file nobody reads and nobody merges.

The decision that would mean something is dropping XcodeGen: commit a native Xcode project as
the source of truth and delete `project.yml`. Not decided. What it would cost:

- `Info.plist` is generated from `project.yml` and gitignored today. It becomes a committed file.
- The reasons travel in `project.yml`'s comments and would have nowhere to live in project
  settings: the "Stamp git state" build phase, `ENABLE_DEBUG_DYLIB: false`, the ad-hoc default
  with `scripts/signing.env` overriding it, and the test target compiling `Sources/` rather than
  hosting the app.
- `scripts/build.sh` and `scripts/run.sh` read the scheme name out of `project.yml`.
- AGENTS.md documents the generate step in several places.

Xcode 27 is the repo's minimum already (`docs/building.md`), so the format is readable here. What
still waits is XcodeGen emitting the format, if `project.yml` stays. Tuist's XcodeProj has an
experimental pull request for it (tuist/XcodeProj#1177). XcodeGen itself has nothing yet. Until
then there is no path from `project.yml` to a `.xcproj` at all.

## Discussed, not decided

- A drawing's marks as text for an agent: one line per mark with its kind and its position as a
  fraction of the image, from a command or on the clipboard beside the PNG. That is enough to crop
  the marked region from the original; a crop per mark would follow. Pete: keep using the app and
  see whether the need shows up.
- Agent pushes piling up in the screenshots folder. Two answers: a name rule for pushed files,
  such as `Agent <what> <state>.png`, so a card reads at a glance, or a second watched folder. Only
  if the push loop proves itself in use.

## Known costs, left alone

- Opening the stack reads extended attributes per card on the main thread (`Agent.of`,
  `Agent.sender`, `Agent.sent` and the origin). Reading `Agent.of` alone took about 4 µs on APFS.
  The card already reads each file's pixel size on the same path. If online-only Dropbox
  placeholders at a large `recentCount` ever make it show, read the attributes where the thumbnail
  decodes, off the main thread, and let the badge appear with the image.
  Measure on the real folder first.
