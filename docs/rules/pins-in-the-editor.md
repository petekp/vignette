# Pins in the editor

How the editor draws, places, selects and opens a pin. The rest of the pins' rules are in `pins.md`, which lists them.

- Hit testing and drawing share the latest pin placement.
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
  drag moves it, and a double-click opens it with any tool and leaves the
  keys in its comment's field: the second press makes the editor's window key, so `pinPress` opens the
  open pin again (`Composer.reopened`). Over the picture
  the Comment tool's pointer is the crosshair with a small pin in the person's colour up and to its
  right (`Cursor.comment`), so it is not taken for a shape tool's. A drag that sizes an area keeps
  the plain crosshair.
- A box just drawn with the Rectangle tool offers to become an area pin (`EditorCore.commentOffer`,
  `docs/editor/tools.md`). The offer lives on the box's note wait (`noteMark.corner`). `reduce`
  takes a press on it, Shift or Option+Return, or `makeComment` before it clears that wait.
  `target(at:)` tests the offer after the handles, so a corner square wins where they meet.
  `makeComment` swaps the box for a pin numbered 0 in one edit. `Composer.box` keeps the box until
  the first comment commits the edit as `convertToComment`. Until then `closeComposer` and Cmd+Z put
  the box back, and `drawingForHost` hands it over.
- A cluster and the toolbar's Comment tool open one list, an `NSMenu` a turn later, under the
  capsule or the tool (`EditorView.showPinList`, `pinListItem`). A pick, a turn later again, goes through `openInView`: `EditorPinUI.onReveal` pans to its teardrop and area, or `onZoom(.fit)`
  when they are larger than `EditorCore.visible`, then the composer opens.
- A new pin has number 0 and is left out of every hand-over (`drawingForHost`) until its first
  comment gives it `nextPin`. The editor opens with the file's `nextPin` and `pieceNumbers` even
  when the file reads as no drawing (`DrawingStore.restore`), so a number a
  deleted pin had is not given again while the file lasts. The popover by a pin is a panel of our own (`PinPopover`) that sends `ComposerInput`; the core owns its state
  (`EditorCore.Composer`) and says when it opens, changes or closes (`.composer`). The popover is
  a window of its own and outlives the editor's unless the core closes it: every way the editor
  leaves its image parks the core, and `park` posts the draft and reports the close
  (`reportComposer`) before it stops reporting. `pin-popover-place.md` says where it opens. A press on a handle of the open pin's
  area resizes it with the popover open (`keepsComposer`); the resize is its own undo step, the
  composer's edit begins again after it (`resumeComposerEdit`), and the field takes the keys back with its caret or selection where it was (`PinPopover.takeKeys`).
