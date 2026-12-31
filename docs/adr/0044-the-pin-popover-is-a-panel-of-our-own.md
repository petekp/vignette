# The pin popover is a panel of our own

Status: accepted, 2026-12-23. Superseded in part by ADR 0048, 2026-12-31: live ink's popovers are our own panels too, and
all of them open and close on springs.

A pin's comments opened in an `NSPopover`. It centres itself on its arrow, and no public API moves
the two apart. So a popover beside the stack, the toolbar or the screen's edge had to give something
up. It lay over the toolbar, covered the area its comments were about, or pointed its arrow at a spot
beside the pin. It also stayed on screen, pointing at nothing, when its pin was panned out of view.

## What happens

The popover is `PinPopoverPanel`, a borderless panel that is a child of the editor's window. Its
arrow stays on the middle of the teardrop's side. Its body slides along the arrow to stay clear of
the toolbar, the stack or thumbnails, the decision rail and the screen's edge. A long thread that would
cover its own area gets shorter and scrolls. When the pin leaves the picture's frame the popover fades out,
and it comes back with the pin, holding the words not yet posted.

It is drawn to look like the system's: Liquid Glass on macOS 26 and later, the popover material before,
cut to one outline round the body and the arrow. `docs/rules/pin-popover-place.md` has the rule for its place.

What AppKit did is now ours to keep right: the outline and its shadow, the opening and closing fades,
who has the keys, the name VoiceOver reads, and the look in a new macOS. The live ink popovers
(`HangingPopover`) and the app's other popovers are still `NSPopover`.

## What was weighed

- Keep `NSPopover` and move the rect it hangs from. The arrow then points beside the pin, and AppKit
  still changes its side when it runs out of room.
- An `NSPopover` where it fits, and our panel elsewhere. That is two looks, two sets of keys and a
  visible change between them as the picture zooms.
- A comment that stays at the picture's edge while its pin is out of view. Pete picked hiding on
  2026-12-23: an arrow at the edge points at nothing.
- A place that covers the area rather than get shorter. Pete picked the clear area on 2026-12-23: the
  area is what the comments are about.
