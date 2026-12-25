# Driving the app

## Before you drive the app

- Launch a test copy with a scratch settings file: `open -g --env VIGNETTE_SETTINGS=<scratch> <app>`.
  Never test against `~/.config/vignette/settings.json`, the user's real config.
- Read `[state]` before every key, click or command, and stop unless `app.bundle` is your build and
  `app.settingsFile` is your scratch file.
- Every checkout builds the same bundle id, so with more than one build on the Mac LaunchServices
  sends `vignette://` to whichever copy it registered last, and that copy's launch replaces the
  instance you started: `open -g -a <your build>/Vignette.app "vignette://…"` aims at yours.
- Launch one copy at a time, behind a lock held only around a launch and a look when agents share
  the Mac, and put the user's own build back after every round.
- A build the user runs from a worktree's build folder is copied to a path no build touches
  before that worktree is rebuilt; a rebuild rewrites the bundle under the running process.
- Never send a synthetic Esc to close the stack or the annotator outside a gated end-to-end
  scenario: if Vignette is not key, the frontmost app gets it, and a terminal running an agent takes
  it as the interrupt key. Use `vignette://dismiss` and `vignette://cancel`.
- Delete test files from the watch folder afterwards. It is the user's real screenshot folder.
- Stop a test copy by its PID before you launch another copy of the same bundle id: `open -a <copy> <url>`
  can start a second instance without `VIGNETTE_SETTINGS`, on the user's real settings file.
- A launch through LaunchServices with no environment is not a test launch. macOS's Quit & Reopen
  after a permission grant, Sparkle's relaunch and a bare `open` are such launches.
  `Launch.isTest` then reads false. The copy reads `~/.config/<its URL scheme>/settings.json`,
  writes Apple's own screenshot settings, can register a login item, runs the updater and reaches
  the person's `~/.claude`, `~/.codex` and `~/.gemini`. The end-to-end copies name a scratch home
  and settings file under `LSEnvironment` in their Info.plist, `/tmp/<bundle id>/home`
  (`scripts/e2e/build.sh`), so one launched that way is still a test launch. For a test by hand,
  launch the copy on that home.

## The steps

1. Change code.
2. `./scripts/build.sh`, then launch the copy as Before you drive the app says. `./scripts/run.sh`
   quits every running Vignette and launches the build on the user's own settings.
3. Drive the app: `open -g vignette://annotate` (or `copy`, `trash`, `last`, `recent`, `state`;
   `open -g vignette://help` logs every command). Plain `open` activates Vignette; `-g` does not.
   Aim each command at your own build with `open -g -a`, as Before you drive the app says.
   When another copy of the bundle id is running `open -a <path>` can launch that
   copy instead of the path given. Launch a test copy only with an explicit
   `open -g --env VIGNETTE_SETTINGS=<path> --env CFFIXED_USER_HOME=<home> <app>`, never on the
   `LSEnvironment` in its Info.plist alone: a bare `open -g` of a copy rebuilt in place can run
   without it, and then it is not a test launch. Running `<app>/Contents/MacOS/Vignette` directly always lands on
   the path given. That last one is the wrong way to test anything about permissions: a process
   launched from the terminal is attributed to the terminal, so the app inherits its Accessibility
   trust and reports itself trusted with no entry of its own in the TCC database. `open -g --env VIGNETTE_SETTINGS=<path> <app>` goes through
   LaunchServices and answers honestly. `[hotkey] modifier tap needs Accessibility permission` in
   the log, or `app.accessibility` in `[state]`, says which one you got. In the `[state]` check, `app.bundle` is
   the key that holds: `build` is `git describe` of the checkout, so worktrees branched from one
   commit stamp the same string, and `settingsFile` reads the same from any copy launched without
   `VIGNETTE_SETTINGS`. Confirming a restored instance needs that same check. `state` is no exception: sent without `-a` it
   launches whichever copy LaunchServices has, on the user's file, and that launch fills in every
   settings key the copy's schema has and the user's file does not.
   Every command but `state`, whose answer is its `[state]` line, ends with one `[<cmd>] ok <detail>`
   or `[<cmd>] error <code> <detail>` line; the
   codes are the `CommandError` cases in `Commands.swift`. `file=` must point inside the watch
   folder, and `install-skill?root=` and the commands `help` marks as needing `debug` (the labs,
   `tweaks` and the `live-ink-*` commands except `live-ink-clear`) are refused, unless settings.json
   has `"debug": true`.
   `add` takes images from outside the folder, as `docs/rules/agent-push.md` says.
   `[annotate] loaded <ms>ms <name>` reports when the editor has the screen-size decode of the
   image, and `[annotate] takes events after=<n>ms reached=true|false` when its window starts
   taking presses.
4. Look: `screencapture -x -R x,y,w,h /tmp/s.png` captures just that region; then read the PNG.
   To crop a full capture, use Python. Do not use `sips`: it ignores `--cropOffset` and crops from
   the centre.
   Send keys with `osascript -e 'tell application "System Events" to key code 36 using command down'`
   (what Return and Cmd+Return do follows the bar's offer, Done or Send, as
   `ToolbarOffer.finishes` says; key code 53 is Esc). The recent stack
   takes key focus, so `keystroke "a" using command down` after `open vignette://recent` selects all.
   For the global hotkey, the sweep gesture, or drag-out, System Events is not enough: use
   `scripts/input.sh` (CGEvent; run it with no arguments for the list). It compiles
   `scripts/input.swift` with `Sources/HotKeySpec.swift` on first use, so it reads the same hotkey
   strings as settings.json. It posts events only because the terminal it runs from is trusted for
   Accessibility. Its coordinates are global Core Graphics points: top-left of the primary
   display, y down, so a display above it has negative y. Every frame in the `[state]` line uses
   the same convention, so a card or annotator frame from there can be clicked as is.
   Before any key or click, read `[state]` and confirm the stack or annotator is up and key: a
   synthetic key reaches whatever is frontmost otherwise, and a click lands in whatever window is
   there. A single `move` does not fire hover; walk the cursor in several steps and confirm
   `stack.hovered` (or the focus) in `[state]` before trusting a capture.
5. Read `~/Library/Logs/Vignette.log`. Every action, URL command, watcher event, and error lands
   there with a `[tag]`. `open -g "vignette://state?tag=<id>"` writes one
   `[state] {json}` line with the tag echoed, so a script waits for its own line.
   Frames are `[x, y, w, h]` in global top-left points, except a drawing's mark's, which is in the
   image's pixels.
   `[app] ready pid=… build=… watching=…` marks the end of launch: after it every command
   answers. A URL the app delegate gets earlier logs its `[url]` line on arrival and is held, as is
   one it gets while held URLs run. After the ready line, they run in arrival order, each behind `[url] waited for setup: <url>`
   (`LaunchGate`).
   Log grammar (`Log.swift`): one event per line, `HH:mm:ss.SSS [tag] …`, details as
   `key=value` pairs; at 5 MB the file rotates to `Vignette.log.1`, replacing the previous
   one. Drawing events: `[drawing] saved|parked|built|named|stitched|put back|removed|swept|dropped <file>`,
   `[drawing] renamed <old> to <new>`, `[drawing] message saved|removed <file>` and `[drawings] <n>`
   after every change to the set. `[stack] shown cards=… files=… listed=…ms shown=…ms decoding=…`
   counts the watch folder from the watcher's index, and times the listing and then the cards'
   presentation. `[undo] undid|redid <step>: …` follows each Cmd+Z and Shift+Cmd+Z that runs a step
   of the timeline ("undid Open Drawing: closed <file>"), and `[undo] can't undo|redo <step>: <why>`
   one whose file has moved since; `[annotate] closed <file> reason=undo` follows the annotator
   closing for one; `[stack] put back cards=<n>` follows the cards coming back
   (`docs/rules/undo-timeline.md`).

A fake screenshot for testing: `screencapture -x -R 200,200,900,560 "<watch folder>/Screenshot test.png"`.
Never retype a
real capture's name to reach it: macOS writes the time with U+202F, a narrow no-break space, before
AM and PM, so a typed path with an ordinary space is a different path and every call on it answers
ENOENT while `ls` still lists the file, which reads as the file being unreadable rather than
misnamed. Take the name from a listing (`os.listdir`, `contentsOfDirectory`) and pass it through.
The prefix is no safer: it is `defaults read com.apple.screencapture name`, the user's to change,
and screen recordings share it, so `Screenshot ….mov` is a recording and only the extension says so.

## What a test launch keeps away from the person's data

A test copy never touches the person's own `~/.claude`, `~/.codex`, `~/.gemini` and `~/.agents`, or
the folders under `~/Library` their own app stores data in: with `VIGNETTE_SETTINGS` set,
`AgentPlugin.roots` leaves out the first three, `AgentPlugins` leaves out the fourth, refuses an
install into the person's own folders and runs no agent tool on the person's own home, and the
launch logs a `[plugin] test launch:` line for each. On the person's own home it keeps its
Application Support, Caches and WebKit folders under its settings file's folder, or the temporary
folder when that one would reach theirs (`Launch.dataHome`), and logs `[app] test launch: … stores
its data under <folder>/Library`. It keeps the app's own defaults in `<bundle id>.test-launch` there
(`Identity.defaults`); only AppKit's record of the status item's place stays in the app's own
domain, under a key of the test launch's own. `scripts/check-app-data-paths.py` fails a path into
`Library` with the bundle id built outside `Identity.swift`. It neither registers nor removes a
login item. It runs no updater, and logs `[update] test launch: no updater`, unless `VIGNETTE_FEED`
names a feed. With one, it checks that feed in place of the release feed. Each of these gates reads
`Launch.isTest`. To test the plugin, also launch with `CFFIXED_USER_HOME=<scratch home>`
(`docs/rules/agent-plugin.md`). It runs no codex, claude, herdr-app, hc or agy (Antigravity's
command line tool) unless `VIGNETTE_CODEX`, `VIGNETTE_CLAUDE`, `VIGNETTE_HERDR_APP`, `VIGNETTE_HC`
or `VIGNETTE_AGY` names one (`AgentTools.forSessions`), since any other found on the Mac reaches the
person's own sessions or account. This covers the plugin too: setup, the Agents tab, the launch's
update and `install-skill` run only the named `claude`, `codex` or `agy` (`PluginHost.binary`), so a
test of the plugin names the tool as well as the scratch home. A session Send starts runs the named
`claude` too (`HerdrLauncher.claudeToRun`). With none named it starts nothing, and the failed send's
line ends `no claude: a test launch runs only the one VIGNETTE_CLAUDE names`. A tool is named by its
absolute path. A started session runs the named `claude` through `/usr/bin/env` with no login shell
(`HerdrLauncher.direct`), so the start itself runs none of the person's startup files. A real `hc` named in
`VIGNETTE_HC` still gives the session herdr-core's other variables, such as `HOME`; the end-to-end
tests name a fake one. A test launch also never asks the login shell where tools are, since that
runs the person's startup files and its answer is their own tools. A named tool therefore runs
with no login shell `PATH`: its own folder, then the app's (`AgentTools.searchPath`). The launch logs
`[tools] test launch: codex=… claude=… herdr-app=… hc=… agy=… agentapi=… antigravity-home=…, from …; login shell not asked`.
It reads no `~/.gemini` and runs no Antigravity `agentapi` unless `VIGNETTE_ANTIGRAVITY_HOME` names
a folder that stands for `~/.gemini`, holding `antigravity/daemon/hub_<port>.json` and
`config/projects`, and `VIGNETTE_AGENTAPI` names the command (`AntigravityServer.geminiHome`,
`AntigravityServer.agentapi`). With no folder named, a send says Antigravity isn't running. The plugin's skill names the copy's own URL scheme and log
(`AgentPlugin.stage`), and every `open` in it names that copy's path with `-a`, so an agent's
command never starts another build of the same bundle id on the person's settings.
