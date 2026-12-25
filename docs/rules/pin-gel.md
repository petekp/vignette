# A pin's gel

In the editor a pin is live ink's gel. The rest of the pins' rules are in `pins.md`, which lists them.

- In the editor a pin is live ink's gel in its colour, the person's blue or the agent's brand
  (`PinGel`, `InkGel.metal`). Two gel layers hold every pin, outline and cluster of the editor,
  each shape carrying its own colour, so many pins cost two drawings a frame. The lower holds the areas'
  outlines and handles, the upper every teardrop, cluster, ring and the comment offer. A rod passes
  under a teardrop and ends at the outer edge of any ring (`EditorPins.hideUnderRings`). What it wears is drawn over it (`PinLayer` without its body) and casts
  `ui.pinGelFaceShadow`. Its top has a `ui.pinGelBevel` bevel, and the pointer's light glints only there, so a
  glint never crosses the number. `ui.pinGelDome` above 0 raises the top from the bevel into a dome
  that share of half the pin's side across. At 0, as it ships, the top is flat inside the bevel.
  `ui.pinGelShade` shades the face by how it faces the light, so the bevel, and a dome where there
  is one, is darker away from it. The pin's edge is
  `ui.pinGelEdge` opaque over dark content, where live ink's translucent edge left the pin soft and
  let the content show through. Over light content its edge turns to its own colour at
  `ui.pinGelDeep`, chosen from the picture's brightness under it (`EditorPins.backdrop`). A person's
  pin turns from live ink's ice to live ink's deep blue, `ui.inkGelDeep`, instead, chosen the way live
  ink chooses (`InkContrast`), and so does its hover card's rim in light mode (`PinShading.deepColor`).
  A pin's teardrop, its area's outline and their handles take one edge, so they read as one colour. It
  is the deep edge only where that wins both under the teardrop and along the strips the outline
  covers, whether or not the outline shows (`PinGel.Tint.pin`). Where the two differ, the ice still
  stands out from both light and dark content, and the person's deep blue all but vanishes on dark.
  The editor remembers which edge each gel shape took. The other edge takes over only once it stands
  out more by `ui.pinGelDeepMargin`, a share of contrast ratio (`InkContrast.deepWins(behind:wasDeep:margin:)`,
  `EditorPins.shownTints`). A zoom changes the picture under a teardrop, which keeps one size on
  screen, and over content near the line between the two edges a choice made afresh each step would
  flip it back and forth. A new picture judges every shape afresh, as a flight's gel does.
  When a shape's edge changes, as a drag, a resize, a zoom or a new picture can make it, it fades from
  the edge it showed over `ui.inkGelColourFade` on live ink's spring (`InkColourFade`,
  `PinEdgeFades`), and the clock draws each step. A new shape, or one whose colours change, shows
  its edge at once. The shader blends a pin's two edges evenly (`sheathOver` in `InkGelLight.h`), so the
  fade changes the look evenly. A hover card's teardrop fades with the editor's teardrop it covers (`EditorPinUI.tintCards`). A
  picture that arrives after the editor opened without one shows each edge at once. Live ink's own
  choices keep `InkContrast.deepWins(behind:)`: its lamp eases between the two colours, and a line's
  colour follows the share of it over each. The gel's shimmer is measured from the screen, not from
  the gel's layer (`InkGel.Uniforms.offset`), so it stays put while the layer's frame steps on its
  32 pt grid (`PinGel.frameStep`) during a zoom or a drag. New shapes draw at once, in the
  transaction that moves the picture, so a zoom's step and its outline reach the screen together.
  Between those, it draws on live ink's clock (`InkClock`), so it is lit from the pointer, and drifts
  and comes to rest as live ink does. The clock leaves the gel alone for `PinGel.clockHold` after the
  editor drew it because the picture moved, as in a zoom's step, or a pin moved, as in a drag or a
  nudge with the arrow keys. The zoom's springs (`zoomTween`, `refitTween`) tick on that clock, at the start
  of each of its refreshes (`Tween.Ticks.inkClock`), so a step always draws the gel before the clock looks at
  it. With display links of their own, the outline was off in the first 200 ms of a zoom in about a quarter
  of the recorded takes. A hover card's spring and the pins' blooms
  tick on the clock too: on their own, a leaving card's rim showed its old picture at its new place on
  6 leaves in 12, and on none of 8 on the clock, in the `vignette-e2e` VM.
  `scripts/check-gel-clock.py`, run by `build.sh --test`, fails a spring near a pin gel that does not tick on
  the clock. A move that no spring steps, such as a pan or a zoom at motion 0, does not get this order: its first step after `PinGel.clockHold` of stillness can still meet a clock draw in the same refresh. A redraw the clock asks for meanwhile, such as for a pointer move, waits for the hold
  to end, since at motion 0 nothing else would move the light to where the pointer stopped. A draw
  for anything else, such as an outline coming or going or a card going back into its teardrop,
  holds nothing back, so the light keeps following a pointer that moves on.
  With both drawing during a zoom, the outline often showed another step than the picture's, up to
  61 px off. `scripts/check-gel-presenters.py`, run by
  `build.sh --test`, fails a drawable presented outside `InkClock` except in the files its
  `ALLOWED` list names, so a new presenter is a decision made in review. An area's outline is a gel rod `ui.pinGelRod` wide in its pin's colour, under its
  pin's teardrop, or on its own while the pin is in a cluster. It shows only while its pin is hovered,
  selected, being placed or open (`EditorCore.outlinedPins`), or its card shows.
  A lone selected area pin's corner handles are squares of its gel, `ui.pinGelHandle` wide and
  joined to the rod, with a square of `ui.pinGelHandleCoreColor`, white as it ships, `ui.pinGelHandleCore` wide in the middle, so they still read
  as a rectangle's handles over dark content (`EditorCore.areaPinCorners`). The tip's corner has no
  square, and a press there resizes the area (`target(at:)`). A selected pin has a ring of
  neutral gel `ui.pinGelRing` wide, `ui.pinGelRingGap` out from its teardrop, white over dark content
  over light content live ink's ice, `ui.inkGelLight`, round an open pin the person made, and graphite round an agent's or a resolved pin (`ui.pinGelRingColor`,
  `ui.pinGelRingDeepColor`, `PinShading.ringDeepColor`), so it stands apart from every pin's colour on both. Graphite would blend with the person's deep blue (1.18:1), and the ice stands out from it (3.7:1).
  The editor's blue selection outline would not stand apart from the person's blue pin. The pin being placed and the open one keep their gel drifting (`EditorCore.activePins`)
  at the motion setting, so Reduce Motion stills it. The hover card has a gel rim `ui.pinGelRim` wide in the pin's colour (`PinGelRim`). The popover
  has none. Cards, Copy, Send and Stitch keep the flat pin. A
  rendering draws the area as a solid rectangle mark.

- A pin on the live screen wears the same gel on its teardrop and its area's outline (`LivePinLayer`),
  its edge chosen from the screen behind it. It keeps a picture only where the gel's light reaches
  (`PinGelPieces`, `docs/live-ink-pins.md`). `InkGelLight.h` holds the light both ways of drawing share, so
  a change to the look belongs there.
- The clock draws every gel of a tick into one command buffer and shows them in one transaction
  (`GelDrawable.show`). Each transaction of its own is another commit to the window server.

- A white border runs outside every pin shape in the editor and in a flight: an area's outline and
  handles, a teardrop and a cluster. It is `ui.pinGelBorder` wide, 1 pt as it ships, chosen by eye as thinner than the measured 1.25 pt, at
  `ui.pinGelBorderOpacity`, and 0 turns it off. It is always white. The gel's edge and the white
  line are two tones, which raises the contrast where the gel alone matched mid-grey text and a
  blue band. At 1 pt a teardrop over mid-grey text measured
  2.64:1, under the 3:1 minimum for a graphic; 1.25 pt measured 3.21:1. At 1 pt an area's outline also stays under 3:1 along much of its length over mid-grey text, a blue band and a photo. The shader draws it from under
  the gel's soft edge and over its glow (`lit` in `InkGelLight.h`). A selected pin's ring and
  its teardrop have none (`PinGel.Shape.bordered`): theirs would fill the gap between them and merge
  the ring into the teardrop. The hover card's rim and body have none (`PinGel(bordered:)`).
