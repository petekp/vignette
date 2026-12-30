# A pin's glass

The rest of the pins' rules are in `pins.md`, which lists them.

- In the editor and on the live screen a pin is clear glass with a line of light round its edge, in its colour: the
  person's blue or the agent's brand. `InkGlass.h` works out the glass, on the surface `InkGelSurface.h` finds, and
  `PinGel` is the layer that shows it. Live ink's lines are still gel (`InkGelLight.h`, `GelLook`).
- Two layers hold every pin, outline and cluster of the editor, each shape carrying its own colour, so many pins cost
  two drawings a frame, in one command buffer (`PinGel.draw`). The lower holds the areas' outlines and handles, the
  upper every teardrop, cluster, ring and the comment offer. A rod passes under a teardrop and ends at the outer edge
  of any ring (`EditorPins.hideUnderRings`). The open and selected pins, and so one a drag moves, are drawn over the other pins and
  the clusters, and a press there takes them (`PinPlacement.front`). What a pin wears is drawn over it (`PinLayer` without its body) and casts
  `ui.pinGelFaceShadow`. It lies over the glass of every pin, so it is cut away where the glass of a later pin covers it, in a flight too (`PinLayer.hideCovered`).
  A number or logo of which less than half is left fades out whole, since the rest can read as another number.
  It comes back once three fifths show, so a pin over it that rises or sinks does not make it blink. A flight takes over how much
  of each number shows from the marks before it (`PinLayer.takeNumber`).
- The springs and fades of the pins step on live ink's clock, and each asks to draw them all again. They draw once a refresh, after the last
  of them has stepped (`InkClock.afterTickers`), and not at all while a hand moves a pin, since that draws them in every refresh
  (`EditorPins.stepped`). A marker that rose while it was dragged drew every pin twice a frame.
- A pin that only moves sets none of its layers anew: `PinLayer.Look` says what they show from the corner of the pin's square.
- The colours of a tint's glass over what it lies on are worked out once a tint (`GlassPaint` in `GlassLook.swift`), and not at every
  pixel. The struct in `InkGlass.h` has the same values in the same order.
- On the live screen the layer has the content behind it show through and cannot bend it. So the shader gives back how
  much of the content each place lets through, and the light it adds. All of its arithmetic is in light, and `encoded` takes the
  result to sRGB. The glass is darkest under the number, which keeps the white number readable on a light page.
- In the editor, and in a flight to or from it, the glass bends the screenshot at its edge, by `ui.pinBend`
  (`PinBackdrop`). Bent glass is opaque, so the shader draws again whatever lies under it: the screenshot from a texture
  (`PinPicture`), the arrows, boxes and texts from a second one, drawn off the main thread when a mark changes and never when a marker moves, and the outlines and
  earlier teardrops from their shapes (`PinGel.Shape.isBeneath`). Something new that the editor draws under the
  markers has to go into one of these, or it vanishes under them. The clear glass turns into bent glass over 0.2 s
  once the texture is there. A flight and the editor share it, so a marker that lands already bends.
- A pin says its state by its light (`PinGel.Shape.Light`) and its height. At rest `glow` is 1. Under the pointer, selected
  or open it is brighter and 8 points higher (`EditorPins.raises`). While an agent works the rim is dark and a slow tide of light goes round it
  (`docs/live-ink-thinking-light.md`). A failed ask puts the light out and leaves dark glass (`out`). A resolved pin is grey
  (`PinGel.Tint.isResolved`) with less than half the light, and half as high. A comment that finishes fills with light and folds away.
- `PinHeight` says how high each marker and outline is over the picture, in points of the marker's own size, from
  `ui.pinElevation`. The shader makes three things of it: the shadow falls farther from the marker, down and a little to the right,
  the shadow gets softer and fainter, and the light the marker throws spreads. `ui.pinShadowSoftness` and
  `ui.pinShadowStrength` turn the shadow, and `ui.pinLight` the light. A marker grows a little out of its tip as it rises
  above its place at rest (`PinHeight.size`), so one at rest is `ui.pinSize` across.
- A pin that a drag moves (`EditorCore.heldPins`) comes up 12 points more on a spring that passes its height a little, and
  settles when the hand lets go (`EditorPins.holds`, `PinRises`). A pin being placed, or whose area is resized, does not.
  With Reduce Motion no pin changes its height: its light alone says that it is raised (`EditorPins.height`). A pin on
  the live screen has no hover, selection or drag, so it stays at rest.
- Each shape's piece reaches as far as its light and its shadow go at its height (`PinGel.Margins`). The margin steps through
  four heights (`PinHeight.rooms`), so a pin on its way up does not lay out a picture of another size at each step. An outline's
  piece ends where its light is under half a step of a colour (`Margins.outline`): the outlines of many areas have most of the pixels.
- The shadow is a second reading of the marker's shape, at the place that casts it (`shadowWay`). A place the glass hides, a
  ring, the light drawn alone and a place past the shadow's reach skip it (`hidesShadow`).
- An outline's rod is one even band of light. Light that changed across it looked like a bevel.
- Where two pins melt together the glass takes the light, the state and the colour of the first (`GelBox.melt`).
- A pin's glass follows what it lies on (`InkContrast.ground`), judged from the picture's brightness under the pin
  (`EditorPins.backdrop`): over light content its light is less pale and its shadow weaker. There a person's pin turns
  `GelLook.deepOnLight` of the way to live ink's deep blue, `ui.inkGelDeep` (`PinShading.deepColor`).
  What a pin is judged to lie on holds within `ui.pinGelDeepMargin` of contrast ratio
  (`EditorPins.shownTints`), and a change fades (`PinEdgeFades`). Live ink's own choices have no margin: its
  gel eases between the two colours, and a line's colour follows the share of it over each. New shapes draw at once, in the
  transaction that moves the picture, so a zoom's step and its outline reach the screen together.
  One light stands still over every marker, outline, line and shadow, above and a little to the left (`lightSlope` in
  `InkGelLight.h`). Neither the pointer nor a marker's place on the screen turns it, so a pin is drawn again only when the
  picture or the pin changes. Live ink's clock (`InkClock`) draws a pin only after a tweak, which wakes it, or a draw that found no picture.
  A pin that waits for it in a window out of sight costs nothing: the clock wakes when a window comes back in sight, and looks
  twice a second only while a layer over the pin is hidden in a window that shows (`GelLayer.waitsInSight`).
  After a second's rest the GPU idles and the spare pictures are gone, so the next drawing holds the main thread for most of a frame
  or more. So a move of the pointer over a picture with pins draws the glass once without showing it or waiting, at most every
  0.5 s (`EditorPins.warm`). A one-pixel clear is not enough here. A hover or a press with no move before it still waits.
  A line drifts only while its look has currents (`InkMarkLayer.drifts`), and it has none as it ships. A gel hosted in a `GelStage`,
  as live ink's demo is, is drawn at the stage's `pinScale`: `GlassLook.point` shortens its edges, shadow and reach. The clock leaves the gel alone for `PinGel.clockHold` after the
  editor drew it because the picture moved, as in a zoom's step, or a pin moved, as in a drag or a
  nudge with the arrow keys. The zoom's springs (`zoomTween`, `refitTween`) tick on that clock, at the start
  of each of its refreshes (`Tween.Ticks.inkClock`), so a step always draws the gel before the clock looks at
  it. A hover card's spring and the pins' blooms
  tick on the clock too: on their own, a leaving card's rim showed its old picture at its new place.
  A move that no spring steps, such as a pan or a zoom at motion 0, does not get this order: its first step after `PinGel.clockHold` of stillness can still meet a clock draw in the same refresh. An area's outline is a glass rod `ui.pinGelOutline` wide (`PinStyle.gelOutline`, Area outline in the panel) in its pin's colour, under its
  pin's teardrop, or on its own while the pin is in a cluster. It shows only while its pin is hovered,
  selected, being placed or open (`EditorCore.outlinedPins`), or its card shows.
  A lone selected area pin's corner handles are squares of its glass, `ui.pinGelHandle` wide and
  joined to the rod, with a square of `ui.pinGelHandleCoreColor`, white as it ships, `ui.pinGelHandleCore` wide in the middle, so they still read
  as a rectangle's handles over dark content (`EditorCore.areaPinCorners`). The tip's corner has no
  square, and a press there resizes the area (`target(at:)`). A selected pin has a ring of
  one flat colour, `ui.pinGelRing` wide, `ui.pinGelRingGap` out from its teardrop. It is drawn over its pin's light,
  which would colour it. A pin whose area shows corner
  handles has none, since the handles already say it is selected. The ring is white where white has 3:1 against
  the picture under it. Elsewhere it is live ink's ice, `ui.inkGelLight`, round an open pin the person made, or
  live ink's deep blue where the ice has less than 3:1, and graphite round an agent's or a resolved pin
  (`PinGel.Tint.ring`, `PinShading.ringDeepColor`).
  The editor's blue selection outline would not stand apart from the person's blue pin. A hover card draws its pin's teardrop at the raised
  height and light (`EditorPins.raised`). The hover card has a glass rim `ui.pinGelRim` wide in the pin's colour (`PinGelRim`). The popover
  has none. Cards, Copy, Send and Stitch keep the flat pin.

- A pin on the live screen wears the same glass on its teardrop and its area's outline (`LivePinLayer`),
  chosen from the screen behind it.

- A pin gel, in the editor, a flight, a hover card or live ink, keeps a picture only where its light
  reaches (`PinGelPieces`), so a large area costs its edge and not its inside. Up to
  `PinGelPieces.mostLayers` pieces are packed into two sheets (`GelSheet`), each piece shown by a layer of its
  own. More pieces, as many pins make, are drawn in their places on one sheet the size of the gel, shown by
  one layer. A flight whose markers change size gives each marker a piece instead, which it scales (`flights-and-presses.md`). So no sheet grows with the number of pins, and none reaches the largest texture a GPU takes.
  The pieces' layers and their sheets' pictures change in one transaction, the one that moves the picture.
  A draw never waits for a picture to be free: it makes another, or shows the last one. Pictures not on show
  are let go after a second at rest, so whatever plays a run of steps after that makes them ahead, one a step
  (`LivePinLayer.readyToFold`). Five pins that folded together made 11 in one step.
  Measured on an M2 at 2x on 2026-12-25, main thread and GPU time in tests with no display, against one
  Metal layer a gel: an area of 1500 x 1000 pt keeps 8 MB where it kept 104, and 50 areas 84 where they
  kept 166. The GPU computes each pixel's distance to the shapes round it instead of reading it from a picture.
  Measured on an M2 at 2x on 2026-12-28, six runs of 240 zoom steps with no display: at the median the main thread took 3.5 ms a step for
  50 areas and 4.4 for 99 points, and the GPU 1.7 and 0.5. At the 99th percentile the GPU took 7.3 and 2.9 ms. Main thread and GPU
  together took over 8.3 ms in 173 of 1,440 steps with 50 areas, 141 of them under 1.5 times, and in 13 with 99 points. At rest they
  took at most 7.4 ms for 50 areas at the 99th percentile, the case with the least room. One marker dragged among 20 took 2.4 ms at the median.
  A pin that waits is drawn three times, twice as the light that goes round it (`LivePinLight`,
  `docs/live-ink-thinking-light.md`). Those two draw only what their mask shows, however much glass melts into the pin. A pin in a flight draws its light itself, in
  one pass that reads the surface once (`PinGel.Tide`).
  A lone drop stays on the stacked sheet however it is stretched. When it moved between the sheets as it grew taller or wider,
  twelve pins that landed with the light on made 74 pictures in the air. A gel whose marker others will melt into makes room for them
  from the start (`PinGel.makeRoom`), so a landing of pins without areas makes none.
  A gel's values go to the GPU with the drawing's commands while they take 4 KB or less (`GelValues`), and in a buffer when they take more.

