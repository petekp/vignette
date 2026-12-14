# Pins in the editor

How the editor draws, places, selects and opens a pin. The rest of the pins' rules are in `pins.md`, which lists them.

- Hit testing and drawing share the latest pin placement. Its inputs include the pins, the image
  dimensions and scale, stitch labels, teardrop size, edge, style and pins kept apart.
- The editor draws pins itself, above the marks, in view coordinates (`EditorPins`), so a teardrop
  is `ui.pinSize` screen pt across at every zoom and on a screenshot of any size, as easy to see
  and to hit on a 5K capture as on a small crop (`EditorCore.pinSide`). Copy, Send and Stitch keep
  the drawing's size, `ui.pinSize` drawing pt. The editor's selection, handles and dots
  (`EditorOverlayLayers`) draw above the pins, since its handles and dots take a press first (`target(at:)`). The editor's `MarkLayers` keeps them in its drawing
  but draws none (`drawsPins`), so a flight made from the editor's marks carries them. The core places them (`EditorCore.pinPlacement`, `PinPlacement`): pins whose
  bodies overlap past `ui.clusterOverlap` of their width draw as one cluster, except the selected,
  the open and a new one. The core needs the visible rect for Shift+Return, and the view sends it
  (`viewChanged`) before each `zoomChanged`. A pin is
  selected, moved, nudged and deleted with the marks, by its `id` in `selection`. A plain click on
  a pin with a number opens its popover and selects it, with any tool, and a click on the open pin
  closes it (`pinPress`, `Click.open`). A new pin, numbered 0, opens so only with the Comment
  tool. A Shift- or Cmd-click adds the pin to the selection or takes it out without opening it, a
  drag moves it, and a double-click opens it with any tool. Over the picture
  the Comment tool's pointer is the crosshair with a small pin in the person's colour up and to its
  right (`Cursor.comment`), so it is not taken for a shape tool's. The toolbar's Comment tool shows
  the teardrop's outline, a template image as wide and heavy as the symbols beside it
  (`ToolbarView.commentIcon`). A drag that sizes an area keeps
  the plain crosshair. A new pin blooms out of its tip the first time it shows, from `ui.pinBloomFrom`
  of its size, on a spring that settles in `ui.pinBloomDuration`, which the motion setting scales
  (`EditorPins`). A drag's pin blooms as the drag starts, its tip following the pointer as it grows, and a
  press's as the press ends. Its selection ring and its area's outline grow with it, and its gel's edge is
  chosen from the picture under its whole size, so the edge does not change as it grows. A drag that ends
  during the bloom lands as it would without it, and the pin goes on growing where it landed. The tip
  takes the pointer's corner of the area, but keeps its side on an axis until the drag has gone
  `metrics.dragDistance` along it (`Pin.Corner(from:to:holding:within:)`). Without that, a hand's
  tremor across the press flipped the teardrop from side to side at the start of a near-vertical drag.
- A box just drawn with the Rectangle tool offers to become an area pin (`EditorCore.commentOffer`,
  `docs/editor/tools.md`). The offer lives on the box's note wait (`noteMark.corner`). `reduce`
  takes a press on it, Shift or Option+Return, or `makeComment` before it clears that wait.
  `target(at:)` tests the offer after the handles, so a corner square wins where they meet.
  `makeComment` swaps the box for a pin numbered 0 in one edit. `Composer.box` keeps the box until
  the first comment commits the edit as `convertToComment`. Until then `closeComposer` and Cmd+Z put
  the box back, and `drawingForHost` hands it over. `EditorPins` draws the offer hollow at
  `ui.pinOfferSize` of a pin and blooms it on the pin bloom's spring.
- A cluster and the toolbar's Comment tool open one list, an `NSMenu` a turn later, under the
  capsule or the tool (`EditorView.showPinList`, `pinListItem`). A pick, a turn later again, goes through `openFromList`: `EditorPinUI.onReveal` pans to its teardrop and area, or `onZoom(.fit)`
  when they are larger than `EditorCore.visible`, then the composer opens. The controller closes the
  list when another image opens or the editor leaves (`closePinList`). While `Model.pinCount`, which
  `EditorPinUI.onCount` sets, is above 0, the tool wears a badge that counts the open pins
  (`Model.openPinCount`), or a checkmark when every pin is resolved, and a press on it while it is
  the active tool, or a press held on it, opens the list (`docs/rules/annotator-toolbar.md`). The list puts the resolved pins after the open ones, under a Resolved heading, their
  titles in the secondary label colour.
- A new pin has number 0 and is left out of every hand-over (`drawingForHost`) until its first
  comment gives it `nextPin`. The editor opens with the file's `nextPin` and `pieceNumbers` even
  when the file reads as no drawing (`AnnotationController.storedNumbering`), so a number a
  deleted pin had is not given again while the file lasts. The popover by a pin is an
  `NSPopover` (`PinPopover`) that sends `ComposerInput`; the core owns its state
  (`EditorCore.Composer`) and says when it opens, changes or closes (`.composer`). The popover is
  a window of its own and outlives the editor's unless the core closes it: every way the editor
  leaves its image parks the core, and `park` posts the draft and reports the close
  (`reportComposer`) before it stops reporting. It opens to the
  right of the teardrop, or to its left when the screen has no room. An area pin with no room on the
  right hangs it under its area, or over it when there is no room under it, from the teardrop's
  column, so the area stays in view (`PinPopoverPlace`). That side is kept while the popover is
  open. Its post button posts as
  Return does, and works only while the field holds words. A press on a handle of the open pin's
  area resizes it with the popover open (`keepsComposer`); the resize is its own undo step, the
  composer's edit begins again after it (`resumeComposerEdit`), and the field takes the keys back with its caret or selection where it was (`PinPopover.takeKeys`).
