# Motion

How every animation moves, and where a display link comes from.

- Every animation goes through `Settings.motionUI`: `ui.motion` (0 to 1) in settings.json scales
  every duration, and the system's Reduce Motion forces 0. Dwell times (`thumbnailSeconds`,
  `markSeconds`, `sendGraceSeconds`) are not motion, nor is live ink's demo's dither from one still to
  the next with Reduce Motion (`docs/rules/ink-demo.md`), and neither is a movement the user's own hand is driving: the
  drag-select's auto-scroll (`ui.autoScrollZone`, `ui.autoScrollSpeed`, `StackLayout.autoScrollSpeed`,
  ticked by a display link in `StackSweep`) follows the drag at its own speed whatever
  the scale says. `"ui": {"motion": 0}` makes the stack appear and leave at once, which is what a
  script wants. Every SwiftUI animation is a spring made by `Anim.spring` (`slideInCurve` "spring"
  included), and the AppKit tweens use `Tween`'s spring curve: an interrupted motion keeps its
  velocity and blends into the new target. These ease instead: live ink's Core
  Animation layers and its popovers' fades (ADR 0027 says why for a closing popover), the fade-in of
  the panel that holds an answer's buttons (`LiveAnswerActions`), the note's target and return key
  moving to their row (`NoteContent.layOut`), the toolbar's words giving way
  (`ToolbarView.words`, `nameSwap`), a mark's draw-on (`ShapeMarkLayer.drawOn`), a sent note's pins flying to its card, whose places are a function of time so the flight can be played backwards (`SentPinsMotion.travelled`), until the springs that land the first take it over (`SentPinsLanding`), the pin popover's
  field growing or losing a line, which eases out on whole points (`PinPopoverColumn`,
  `docs/rules/pin-popover.md`), the menu bar intro, the menu bar icon's crossfade (`setIcon`), and
  the card slide-in's eased choices for `ui.slideInCurve` (`Anim.swiftUI`).
  The light in a comment's tag (`TagLight`) arrives and leaves on springs, and between them moves at a steady speed
  that `ui.motion` does not scale. At 0, and with Reduce Motion, it fades to one even level instead of moving.
  As an `@` search starts and ends, only the caret moves, between the message field and the session control on a 0.3 s spring
  the window server runs (`CaretTrip`). A key ends the trip at once, and the letters are drawn in place without waiting for it. The
  control keeps its width until a pick, and with Reduce Motion the caret is in its new place at once. As the search starts, the
  logo and the name give way to the `@` at once. As it ends, the `@` and its letters fade out while the logo and the name fade in
  where they stood (`ToolbarView.searchEnd`), so the control is never empty. A target that changes outside a search goes before the next one comes (`nameSwap`).
  A fade that moves nothing may keep its duration under Reduce Motion, as Apple's guidance gives a
  crossfade in place of motion: it scales by `Settings.fadeScale`, which `ui.motion` still sets and
  Reduce Motion leaves alone. A deleted card fades out that way, whose picture otherwise peels off (`docs/rules/peel.md`), and so do
  the words on a sent card, which otherwise blur into the next: the old ones fade out, then the new ones fade in, so two
  texts at different heights never show together (`SendOverlay.wordsChange`).
  `scripts/check-animations.py`, run by `build.sh --test`, fails any other eased curve
  (`docs/rules/flights-and-presses.md`). `Tween.spring` is the closed form of a spring, critically
  damped unless it is given a bounce, so a late tick lands where the spring really is by then. Do not step it forward by hand:
  integrating it overshoots by hundreds of points after one late tick. `StackPush` is the one exception, since its springs
  pull on each other and have no closed form. It splits a frame into steps of 1/960 s or less, so a late tick is as exact as an
  early one and the motion is the same at any refresh rate. After a stall of more than a second it goes on from where it was.
- A display link comes from `ScreenLink`, which moves it to the main screen, or to the one it was
  given, when the screens change.
  A link made on one display stops when that display is unplugged, and what it drives freezes.
  `scripts/check-display-links.py` fails any other `displayLink(target:)`.

## Which rate each animation reached

- Every animation shows as many frames a second as its screen can: 120 on a 120 Hz screen, not 60 evenly spaced ones.
- `FrameMeter` counts the frames of each animation a display link drives, and writes one `[frames]` line as it comes to rest.
  `ScreenLink` and `Tween` do that for whatever they drive, so a new animation needs no code for it. The line names the
  target's type, a tween's file and property, or the `name` given.
- `screen` is the most the screen can show, `link` the rate macOS ran the display link at (lowest and highest when it
  changed), and `rate` the animation's own. `late` counts the frames more than one and a half refreshes after the one before.
  Metal can tell of a frame after a later one. `out-of-order` counts those, and `late` and `longest-ms` can then be too high.
- `by` says what was counted. `by=display` is the time the display showed each frame, which only Metal tells (the peel).
  `by=refresh` is each refresh the link asked for a step at, and `by=draw` each time SwiftUI drew: a full rate there says the app
  kept up, not that the display showed every frame. SwiftUI can draw more than one step in a refresh, which hides a late one,
  so for a SwiftUI animation count the refreshes of a `ScreenLink` that runs as long as it moves. `behind-ms` is the time from the refresh a frame was for to the display showing it, and for
  `by=refresh` from the refresh to the step.
- A line under the screen's rate ends with the power source, Low Power Mode and the thermal state (0 is cool, 3 is critical).
- A link that asks for less than the screen's rate is at rest and is not counted. Core Animation's and SwiftUI's own animations are
  not counted either: neither says when a frame was shown. The decision panel's moves are Core Animation's, and their line
  has the main thread's turns while they last (`by=turn`, `DecisionRailFrames`).
