# Pins

A pin is a numbered teardrop that holds comments, at a point or over an area of a screenshot. The
rest of the editor's and the drawings' rules are in `editor-and-drawings.md`. How a comment on a shared pin
reaches an agent session as it is posted, and a draft pin's waits for Send (`PinCommentDeliveries.swift`, `PinCommentRules.swift`,
`PinPopover+Delivery.swift`, `AppDelegate+CommentDelivery.swift`) is in `live-comments.md`.
The popover's comments and the hover card are in `pin-popover.md`.

This file has what a pin is, how cards, flights and renderings draw it, its comments' ids and a
stitch's pins. The rest of the pins' rules are one file per topic:

- `pins-in-the-editor.md`: how the editor draws, places, selects and opens a pin, a new box's offer
  to become one, the pin list, and a new pin's number and popover.
- `pin-gel.md`: a pin in the editor as live ink's gel, its edge, ring, outline and handles, and the
  clock that draws it.
- `pin-makers.md`: an agent's pins (`pins=`), and how a pin's maker decides its colour and face.
- `resolved-pins.md`: resolving and reopening a pin, and what a hand-over leaves out.

- A pin is drawn above every mark, as a teardrop whose tip is its point, or the corner of its area
  where the drag that made it ended (`Pin.Corner`, stored as `corner`), mirrored by a resize that
  takes a side past the opposite one. Its body goes up and to the right, or up and to the left from
  a bottom-left corner, so it stays outside the area (`Pin.leansLeft`). Where that body and its
  edge would cross the picture's top edge it goes below the tip, and where they would cross a side
  edge it goes to the other side. A body those edges would put inside its own area turns the first
  other way that keeps it out. A cluster opens to the side its first teardrop faces. The
  orientation is worked out each time from the picture at the drawing's own size and is never
  stored, so every drawer agrees (`PinTeardrop.facing`). A body that would cover a stitch's piece
  number turns away from it (`Drawing.pieceNumbers`). `MarkLayers` shows pins with `PinLayer`
  and `MarkRendering` draws them with `Pin.draw`, from the same paths. On a card a pin has its
  own look (`PinShading`): a gradient, a white hairline and a soft shadow. In the editor it is gel
  (`pin-gel.md`). A rendering keeps the marks' white edge. `MarkLayers` clusters them as
  `PinPlacement` does at the drawing's own size. A card's teardrops scale with its picture, as a
  rendering's do, and a flight shows the card's clusters. A flight between a card and the editor
  scales each pin about its tip on every frame (`MarkLayers.PinGrowth`), so its size on screen
  moves from the card's to the editor's `ui.pinSize` as the picture's zoom does, and lands at the
  editor's size. The way home shrinks it back the same way. On the way the flat body crossfades
  into the editor's gel (`MarkLayers+Gel.swift`). A flight between two cards stays flat.
- A PNG rendering draws pins as `Drawing.renderedTeardrops` places them, since its reader cannot
  hover. It outlines every area in its pin's colour. A body that would overlap an earlier pin's
  body or a piece number tries its other orientations, then moves clear, and a line in the pin's
  colour joins it to its place. Copy (Done, Cmd+C), Copy on a card, a drag and a stitch's first copy
  render `Rendering.Layout.withComments`. A drawing with pins then gets its comments listed below
  a wide screenshot or right of a tall one (`CommentList`), and the clipboard's text is each path
  followed by its pins' words (`Pin.clipboardWords`). The list's area is capped, so a rendering's
  memory stays bounded: the pins past the cap become one line saying how many did not fit. Send
  renders `.picture`, the screenshot's size, and its line carries the words.
- Each comment has an `id` (`Pin.Comment.id`), written in the drawing file, its history and a
  request's `pins.json`. An edit of its words keeps it. A paste, a duplicate or a stitch gives the
  copy's comments new ones (`Pin.Comment.copied`). A comment from a file without ids reads with
  `Pin.Comment.standInID`, made from its pin's id and its place in the list, and `EditorHistory.basis`
  leaves comment ids out, so such a file keeps its history (`docs/drawing-file.md`).
- A stitch makes its pieces' pins its own. They are renumbered from 1 in piece order and get new
  ids, and so do their comments, since each piece keeps its own (`Stitch.Composition.pins`). The stitch's drawing holds them
  and where each piece wears its number, and is written before its card appears. Its first copy
  is the rendering with the list, and the card's Copied notice waits for that rendering. A stitch
  of pieces with pins is refused when a piece could not be read or the pins number over 99, and a
  card says why (`Stitch.refusal`). A stitch without pins writes a drawing holding only its
  `pieceNumbers`, so a pin added later turns away from them, and copies its picture as before.
  That file counts as a drawing in `Drawings.keys`, so a rename and the sweep carry it, but it
  reads as no drawing (`Drawing.isFiled`, `DrawingStore.readNumbering`).
