# Every comment's popover is our own panel, and opens on springs

Status: accepted, 2026-12-31. Supersedes ADR 0027. Supersedes the part of ADR 0044 that keeps live ink's popovers
`NSPopover`s.

A live comment's note and its reply were `NSPopover`s, and a pin's comments were in a panel of our own. The two faded in and
out. Pete chose a motion in which the popover grows out of its marker as a large teardrop, the far edge first and the shoulders
beside the arrow last. No public API changes the outline of an `NSPopover`, so it cannot grow that way.

## What happens

Both are a `PopoverPanel`: `PinPopoverPanel` in the annotator and `HangingPanel` over a live app. `PopoverOutline` draws one
outline round the body and its arrow, and `PopoverMotion` moves it. The motion is seven shares from 0 to 1, each on its own
spring, stepped once a refresh. Turned round in the middle, each spring keeps its place and its speed. A close is critically
damped. A comment sent to a session starts to close at Return, in about a third of the time, so that its pins can fly past
where it was. With Reduce Motion the popover fades whole and moves nothing.

`ui.popoverLength`, `ui.popoverThickness` and `ui.popoverBounce` tune it, and ship as Pete left them on the page he tuned it
on. The body's width, depth and shoulders open 10 to 20 % sooner than on that page, so that the words can be read no later
than they could before.

What AppKit did for a live comment is now ours to keep right too: the keys, the levels and Spaces of the window it hangs
from, the side it opens on, its name to VoiceOver, and its look in a new macOS.

## What was weighed

- Keep `NSPopover` and move its window or a layer over it. Its outline is drawn by AppKit, so the body could only scale or slide.
- Draw the motion with a picture of the popover and show the real one once it ends. The words would be typed into a window
  nobody could see yet, and the picture's glass would not change with the page behind it.
- Fade a close, as ADR 0027 did, since nothing turned one round. A pin can now be opened again while its popover closes.
- System glass in a shape macOS animates itself. Its shapes are rectangles, capsules and circles, and none has an arrow.
  Glass cut to a free path is drawn again each step, which takes about 3 ms of a step's 8.3 ms.
