# Where a pin's popover and hover card open beside the stack

- With the recent stack beside the editor, the open pin's popover and the hover card stay in the
  screen beside the column as it is drawn, less `ui.annotationToolbarGap`
  (`ThumbnailController.roomBesideStack`, which `EditorPinUI.roomBesideStack` hands the editor). That
  room is narrower than `annotatorRoom` whenever the editor's frame leaves the column wider than
  its narrowest, so `annotatorRoom` cannot stand in for it. While the decision rail is shown, the
  room is the screen left of the rail, less the same gap (`DecisionRailPanel.shownFrame`), so neither
  opens over the rail. It is nil with no stack and no rail, and with lone thumbnails, and the
  popover then keeps to the screen as AppKit does.
- `NSPopover` centres itself on its arrow. It slides off that centre, or takes another side, only at the
  edge of the screen's visible frame, and no public API moves the two apart (measured on macOS 27.2). So beside the stack the
  rect it hangs from moves instead (`PinPopoverPlace`), and the arrow points as near the teardrop as leaves the
  popover beside the column.
- The side is chosen as the popover opens: right of the teardrop, then, for a point pin, its left. For an area pin
  it is under the area, then over it, where a popover centred on the teardrop clears the column. Where
  neither does, it is whichever of under, over and left of the area puts the arrow nearest the
  teardrop with the area in view. When no side leaves the area in view, it is left of the teardrop, over the area.
- The side is kept while the popover is open. A zoom, a pan or a taller comment moves the popover along or
  toward its pin, over the area or the teardrop if need be, before AppKit would lack the room and flip
  it (`PinPopover.grow`). With no stack beside it, AppKit still flips a popover that outgrows its side.
- `AnnotationController.moveFrame` reports the frame to the stack before it sizes the editor, so a zoom step
  places the popover beside the column's width for that step. Any other change of the room, by the
  stack or by the screen, reaches the popover through `EditorView.stackChanged`, which slides it there on a
  `relayoutDuration` spring. A screen change calls it before the editor's refit, whose first step would otherwise
  move the popover in one frame.
- The hover card turns away from the column as from the screen's edge. Beside the stack an open card keeps the way
  it faces across while it fits, since the column's edge moves as the picture zooms.
