# Measuring and testing

Measuring a handoff or a flicker: a burst of `screencapture -x -R x,y,w,h` reaches about 12 frames a
second; `screencapture -x -v` records the region at 60, and the frames read back with AVFoundation
give a per-frame position of an edge or the mean brightness of a band, which is how a one-frame
step, a doubled shadow, or a mismatch between a frame and its picture is proven or ruled out.
Compare before and after on the same driven sequence. `scripts/measure/frames.sh` reads a recording
back; the top of `scripts/measure/frames.swift` says what each subcommand takes. A fault
that shows for a frame on some repeats only is counted over many: a scenario that repeats the
motion in one recording, both builds run twice in one boot, and a script that finds the fault in
every frame. A `[gel]` line in the log says a pin gel's
draw found no picture free to draw into, so its pins show at their last place for that step.

Measuring a stutter: launch the app under Instruments and drive it as `docs/rules/driving-the-app.md` says.
`xcrun xctrace record --template 'Time Profiler' --instrument 'Core Animation Commits' --env
VIGNETTE_SETTINGS=<scratch> --time-limit 75s --output perf.trace --launch -- <app>` (a
`--launch` also replaces the running instance; the Animation Hitches template attached to a
running process records no commits or samples on macOS). `xctrace export --xpath
'/trace-toc/run[@number="1"]/data/table[@schema="coreanimation-commit-interval"]'` gives every
commit with its duration; a commit over 8.3 ms dropped a frame at 120 Hz. `time-profile` samples
on the main thread that run without a gap are a stall; the frames from the `Vignette` binary name
the code. Trace time zero is about `[app] launched` minus the first sample inside
`applicationDidFinishLaunching`, which lines the trace up with the log.
`scripts/measure/commits.py <trace>` prints that table as quarter seconds of work, or `--at` the
windows after given times. Compare before and after on the same driven sequence; a single run
varies, and so does the build: `scripts/run.sh` builds Debug and the stage copy is Release. Check that the driven sequence does what it is meant to:
the stack narrows only when the annotator's frame comes near it, and `stack.widthScale` in `[state]` says whether it did.

The end-to-end tests: `scripts/e2e/e2e.py run` builds the test copy and runs the scenarios that
`scripts/e2e/scenario_list.py` lists, each on a fresh scratch home, settings file and watch folder. `--input` adds the scenarios that post keys and clicks, each
gated on the test copy's own state; `Vignette E2E` and the terminal that runs
them need Accessibility and Screen Recording, granted once by hand; most live ink scenarios need
Screen Recording even without `--input`. On macOS 15, the run's first screen capture
can raise a prompt asking whether the terminal may "bypass the system private window
picker". While that prompt is up, the test copy cannot become active, so every scenario that needs the keys stops at its gate.
Allow it and run again.

Testing Send without a real session: a Claude Code session is an inbox folder under the copy's
Application Support (`Identity.applicationSupportURL`, which for a copy on your own home is
`<settings folder>/Library/Application Support/<bundle id>`, or the folder its `[app] test launch:` line names), `claude-sessions/<pid>/` with `session`, `cwd` and a fresh `alive`, and `<pid>`
a live process (`App.fake_session` in the runner). Send writes its request line there. A Codex
thread is listed by a fake codex that `VIGNETTE_CODEX` names (`App.fake_codex`,
`scripts/e2e/fake_codex.py`): it answers `app-server`'s `initialize` and `thread/list`, and records
each `codex queue --thread <id> --message <line>`, which is how Send hands a Codex thread its line. Launched
with `--env CFFIXED_USER_HOME=<folder>`, the app takes that folder for the home folder, so the Agents
tab and setup read and write a scratch `.claude` rather than the user's; its log is then under that
folder's `Library/Logs`, which must exist before the launch, or the log lines are dropped. A
scratch home moves files, not preferences: `defaults` and `UserDefaults` ignore
`CFFIXED_USER_HOME` and write the real `~/Library/Preferences`. A
test copy's preferences are kept apart from the person's by its bundle id, in `<bundle id>` and,
as a test launch, `<bundle id>.screencapture`. So its screenshot location is
`defaults write <bundle id>.screencapture location <watch folder>`.

A unit test that places a window, or a frame inside the editor's window, sizes it from the screen it
runs on (`NSScreen.main.visibleFrame`), never from fixed points. CI's runner has a smaller screen than
the Macs the suite runs on by hand.
