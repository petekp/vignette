# Pins

A pin is a numbered teardrop that holds comments, at a point or over an area of a screenshot. The
rest of the editor's and the drawings' rules are in `editor-and-drawings.md`. How a comment reaches
an agent session as it is posted (`PinCommentDeliveries.swift`, `PinCommentRules.swift`,
`PinPopover+Delivery.swift`, `AppDelegate+CommentDelivery.swift`) is in `live-comments.md`.
The popover's comments and the hover card are in `pin-popover.md`.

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
  (below). A rendering keeps the marks' white edge. `MarkLayers` clusters them as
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
  (`AnnotatorToolbarView.commentIcon`). A drag that sizes an area keeps
  the plain crosshair. A new pin blooms out of its tip the first time it shows, from `ui.pinBloomFrom`
  of its size, on a spring that settles in `ui.pinBloomDuration`, which the motion setting scales
  (`EditorPins`). A drag's pin blooms as the drag starts, its tip following the pointer as it grows, and a
  press's as the press ends. Its selection ring and its area's outline grow with it, and its gel's edge is
  chosen from the picture under its whole size, so the edge does not change as it grows. A drag that ends
  during the bloom lands as it would without it, and the pin goes on growing where it landed.
- A box just drawn with the Rectangle tool offers to become an area pin (`EditorCore.commentOffer`,
  `docs/editor.md` section 3). The offer lives on the box's note wait (`noteMark.corner`). `reduce`
  takes a press on it, Shift or Option+Return, or `makeComment` before it clears that wait.
  `target(at:)` tests the offer after the handles, so a corner square wins where they meet.
  `makeComment` swaps the box for a pin numbered 0 in one edit. `Composer.box` keeps the box until
  the first comment commits the edit as `convertToComment`. Until then `closeComposer` and Cmd+Z put
  the box back, and `drawingForHost` hands it over. `EditorPins` draws the offer hollow at
  `ui.pinOfferSize` of a pin and blooms it on the pin bloom's spring.
- A cluster and the toolbar's Pins button open one list, an `NSMenu` a turn later, under the
  capsule or the button (`EditorView.showPinList`, `pinListItem`). A pick, a turn later again, goes through `openFromList`: `EditorPinUI.onReveal` pans to its teardrop and area, or `onZoom(.fit)`
  when they are larger than `EditorCore.visible`, then the composer opens. The controller closes the
  list when another image opens or the editor leaves (`closePinList`). The bar shows the button while
  `Model.pinCount`, which `EditorPinUI.onCount` sets, is above 0, and Tab reaches it after the tools.
  Its badge counts the open pins (`Model.openPinCount`), and is a checkmark when every pin is
  resolved. The list puts the resolved pins after the open ones, under a Resolved heading, their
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
- An agent's pins come with `pins=` on `add` and `show` (`AgentPins.swift`, format in `docs/commands.md`),
  as its marks come with `marks=`: new pins, or answers added to the person's pins as the agent's
  comments. `AgentPin.join` turns them into the pins as they will be: new ones placed in px inside
  the image and numbered from `nextPin`, answers found by number or `id` among the numbered pins.
  Each comment holds the time of the call (`Pin.Comment.at`), and the session `session=` names and
  its name, `from=` (`Pin.Comment.session` and `sessionName`, from `AgentAuthor`). A name the
  session list gives after the comments joined is given to every comment of that session that has
  none, in the stored drawing, in the editor's when it is open there, and in their undo and redo
  steps (`Drawings.name`, `EditorCore.name`), as no step of its own. A person's edit of an agent's
  comment makes it theirs, without a session. `AgentPin.problem` refuses a list
  that names a pin the drawing lacks or overflows 99, before anything is shown or written. With
  `show` as with `add`, they join the drawing at once, as one undo step with the marks.
- Who wrote a pin's first comment is its maker (`Pin.maker`, `PinMaker`), and decides its colour
  everywhere, renderings included. A person's pin is in live ink's blue (`PinStyle.personColor`): flat, on
  cards, in flights, menus and renderings, it is the ice, `ui.inkGelLight`. `ui.personColor` stays the
  colour of the person's marks only. An agent's is in its
  brand's colour (`Agent.brandColors`): Claude's is the fill of `claude.svg`, `#d97757`, and
  Codex's is black, as its one-colour logo is. Antigravity's is `#3b8bfd`, the blue that covers
  most of its arch. Another agent's pin is in `ui.agentColor`.
  `MarkStyle.painting` puts the pin's colour in for its maker's, so every drawer keeps taking
  `.person` or `.agent`. On screen (`PinFace`), a person's pin wears its number. An agent's pin wears its logo
  in the words' colour, or the first letter of its name when the bundle has no logo for it, or
  `Agent.fallbackSymbol` when it gave no name. A person's pin an agent answered also wears a dot
  that is that agent's avatar, its logo on its colour or Codex's black on white (`ui.pinOneColourLogoSize` of the dot across), on the rim across from the tip (`Pin.answeringAgent`).
  Copy, Send and Stitch draw a number on every pin and no dot, so the picture matches the "Pin 3:"
  in the words beside it. A pin's row in a menu shows no dot either. A cluster keeps its numbers, in its pins' one maker's colour.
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
  The editor remembers which edge each gel shape took. The other edge takes over only once it stands
  out more by `ui.pinGelDeepMargin`, a share of contrast ratio (`InkContrast.deepWins(behind:wasDeep:margin:)`,
  `EditorPins.shownTints`). A zoom changes the picture under a teardrop, which keeps one size on
  screen, and over content near the line between the two edges a choice made afresh each step would
  flip it back and forth. A new picture judges every shape afresh, as a flight's gel does. Live ink's own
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
  of the recorded takes (`docs/zoom-start-gap-2026-12-07.md`). A redraw the clock asks for meanwhile, such as for a pointer move, waits for the hold
  to end, since at motion 0 nothing else would move the light to where the pointer stopped. A draw
  for anything else, such as an outline coming or going or a card going back into its teardrop,
  holds nothing back, so the light keeps following a pointer that moves on.
  With both drawing during a zoom, the outline often showed another step than the picture's, up to
  61 px off (`docs/pin-zoom-jitter-2026-12-06.md`). `scripts/check-gel-presenters.py`, run by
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
- A resolved pin's ask is done (`Pin.resolved`, `Pin.Resolution`). It keeps its number, place and
  comments, and is grey, the system grey `#8e8e93` (`ui.pinResolvedColor`, which `PinShading.color` reads): in the editor's
  gel, on cards and in flights, in its hover card's rim, and in menus. It clusters
  only with resolved pins, so a cluster is all grey or all in colour (`PinPlacement`). A ✓ on the
  first comment's top line in the popover resolves the pin (`ResolveAction`, `pin-popover.md`).
  It is one "Resolve" undo step, with the field's words posted in it while it holds some
  (`ComposerInput.resolve`). A resolved pin's popover opens on "Resolved by Claude, 1 min. ago"
  (`PinResolveControls`), its comments in the secondary label colour, its field's placeholder
  "Reply to reopen", and its ✓ filled, which reopens it. Reopen is one "Reopen" step, after any
  draft is posted. A new comment reopens
  the pin in its own step, since it asks again. The hover card adds "Resolved by …" after the
  replies. VoiceOver says "resolved" after a resolved pin's name, and offers Resolve or Reopen as an
  action on the pin. The canvas has no contextual menu, so neither is in one.
- Copy (Done, Cmd+C), Copy on a card, a drag, a stitch's first copy and Send leave resolved pins out
  (`Drawing.handedOver`). A rendering, the clipboard's words, Send's line and `pins.json` then hold
  only open pins, and a drawing with no marks whose pins are all resolved copies the screenshot
  itself. Copied items pasted inside Vignette (`CopiedItems`) and a stitch's drawing keep resolved
  pins resolved.
- An agent resolves a pin with `"resolve": true` on an answer in `pins=`, or with `--resolve` on a
  reply, naming pins its `--comments` answer. The pin is then resolved by that agent, at the time of
  its comment (`AgentAuthor.resolution`, `Pin.answered`). An answer without it reopens a resolved
  pin. A new pin takes no `resolve`.
