# A pin's gel

The rest of the pins' rules are in `pins.md`, which lists them.

- In the editor a pin is live ink's gel in its colour, the person's blue or the agent's brand
  (`PinGel`, `InkGelPieces.metal`). Two gels hold every pin, outline and cluster of the editor,
  each shape carrying its own colour, so many pins cost two drawings a frame, in one command buffer (`PinGel.draw`). The lower holds the areas'
  outlines and handles, the upper every teardrop, cluster, ring and the comment offer. A rod passes
  under a teardrop and ends at the outer edge of any ring (`EditorPins.hideUnderRings`). What it wears is drawn over it (`PinLayer` without its body) and casts
  `ui.pinGelFaceShadow`. Its top has a `ui.pinGelBevel` bevel, and the pointer's light glints only there, so a
  glint never crosses the number. The pin's edge is
  `ui.pinGelEdge` opaque over dark content, where live ink's translucent edge left the pin soft and
  let the content show through. Over light content its edge turns to its own colour at
  `ui.pinGelDeep`, chosen from the picture's brightness under it (`EditorPins.backdrop`). A person's
  pin turns from live ink's ice to live ink's deep blue, `ui.inkGelDeep`, instead, chosen the way live
  ink chooses (`InkContrast`), and so does its hover card's rim in light mode (`PinShading.deepColor`).
  A pin's edge changes only when the other one stands out more by `ui.pinGelDeepMargin`
  (`EditorPins.shownTints`), and it fades (`PinEdgeFades`). Live ink's own choices have no margin: its
  lamp eases between the two colours, and a line's colour follows the share of it over each. New shapes draw at once, in the
  transaction that moves the picture, so a zoom's step and its outline reach the screen together.
  Between those, the gel draws on live ink's clock (`InkClock`), so it is lit from the pointer, and drifts
  and comes to rest as live ink does. The clock leaves the gel alone for `PinGel.clockHold` after the
  editor drew it because the picture moved, as in a zoom's step, or a pin moved, as in a drag or a
  nudge with the arrow keys. The zoom's springs (`zoomTween`, `refitTween`) tick on that clock, at the start
  of each of its refreshes (`Tween.Ticks.inkClock`), so a step always draws the gel before the clock looks at
  it. A hover card's spring and the pins' blooms
  tick on the clock too: on their own, a leaving card's rim showed its old picture at its new place.
  A move that no spring steps, such as a pan or a zoom at motion 0, does not get this order: its first step after `PinGel.clockHold` of stillness can still meet a clock draw in the same refresh. An area's outline is a gel rod `ui.pinGelRod` wide in its pin's colour, under its
  pin's teardrop, or on its own while the pin is in a cluster. It shows only while its pin is hovered,
  selected, being placed or open (`EditorCore.outlinedPins`), or its card shows.
  A lone selected area pin's corner handles are squares of its gel, `ui.pinGelHandle` wide and
  joined to the rod, with a square of `ui.pinGelHandleCoreColor`, white as it ships, `ui.pinGelHandleCore` wide in the middle, so they still read
  as a rectangle's handles over dark content (`EditorCore.areaPinCorners`). The tip's corner has no
  square, and a press there resizes the area (`target(at:)`). A selected pin has a ring of
  neutral gel `ui.pinGelRing` wide, `ui.pinGelRingGap` out from its teardrop, white over dark content.
  Over light content it is live ink's ice, `ui.inkGelLight`, round an open pin the person made, and graphite round an agent's or a resolved pin (`ui.pinGelRingColor`,
  `ui.pinGelRingDeepColor`, `PinShading.ringDeepColor`), so it stands apart from every pin's colour on both. Graphite would blend with the person's deep blue (1.18:1), and the ice stands out from it (3.7:1).
  The editor's blue selection outline would not stand apart from the person's blue pin. The pin being placed and the open one keep their gel drifting (`EditorCore.activePins`)
  at the motion setting, so Reduce Motion stills it. The hover card has a gel rim `ui.pinGelRim` wide in the pin's colour (`PinGelRim`). The popover
  has none. Cards, Copy, Send and Stitch keep the flat pin.

- A pin on the live screen wears the same gel on its teardrop and its area's outline (`LivePinLayer`),
  its edge chosen from the screen behind it.

- A pin gel, in the editor, a flight, a hover card or live ink, keeps a picture only where its light
  reaches (`PinGelPieces`), so a large area costs its edge and not its inside. Up to
  `PinGelPieces.mostLayers` pieces are packed into two sheets (`GelSheet`), each piece shown by a layer of its
  own. More pieces, as many pins make, are drawn in their places on one sheet the size of the gel, shown by
  one layer. So no sheet grows with the number of pins, and none reaches the largest texture a GPU takes.
  The pieces' layers and their sheets' pictures change in one transaction, the one that moves the picture.
  A draw never waits for a picture to be free: it makes another, or shows the last one. Pictures not on show
  are let go after a second at rest, so whatever plays a run of steps after that makes them ahead, one a step
  (`LivePinLayer.readyToFold`). Five pins that folded together made 11 in one step.
  Measured on an M2 at 2x on 2026-12-25, main thread and GPU time in tests with no display, against one
  Metal layer a gel: an area of 1500 x 1000 pt keeps 8 MB where it kept 104, and 50 areas 84 where they
  kept 166. The GPU works longer, since it computes each pixel's distance to the shapes round it instead
  of reading it from a picture: 4.0 ms at the 99th percentile for 50 areas where it took 2.5, 1.4 for 99
  points where it took 1.0. Of the steps of a zoom or a pan, 2 to 5% took over 8.3 ms, where 21 to 33% did.
  `InkGelLight.h` holds the light pins and live ink's lines share, so a change to that look belongs there.

- A white border runs outside every pin shape in the editor and in a flight: an area's outline and
  handles, a teardrop and a cluster. It is `ui.pinGelBorder` wide, 1 pt as it ships, chosen by eye as thinner than the measured 1.25 pt, at
  `ui.pinGelBorderOpacity`, and 0 turns it off. It is always white. The gel's edge and the white
  line are two tones, which raises the contrast where the gel alone matched mid-grey text and a
  blue band. At 1 pt a teardrop over mid-grey text measured
  2.64:1, under the 3:1 minimum for a graphic; 1.25 pt measured 3.21:1. A selected pin's ring and
  its teardrop have none (`PinGel.Shape.bordered`): theirs would fill the gap between them and merge
  the ring into the teardrop. The hover card's rim and body have none (`PinGel(bordered:)`).
