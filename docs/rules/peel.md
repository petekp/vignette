# A deleted card peels off

- Deleting a card peels its picture off the stack like a sticker. The top left corner lifts first, the
  sheet follows its curl, and it leaves over the right edge of the stack's screen, where the window
  clips it. Every card peels the same way and takes the same time, whatever its size. The path is
  `PeelPath`, and it never takes the sheet over the desktop left of the column. The sheet deleted first
  lies over the later ones, and in one delete the newest card's lies over the others (`PeelSheets.fromLowest`).
- The sheets lie over every card, control and flight of the stack. Their window has a level above the
  stack's (`PeelSurface`), because a click orders the stack to the front of its own level, which would
  hide a sheet already in the air. The annotator's toolbar shares that level and stays over the sheets.
- Only the picture waits. The file goes to the Trash, the focus moves and Undo is ready as the key is
  pressed. `StackModel.removeCards` takes the card out at once, and a `StackGap` holds its place.
  Actions, selection and the keys read `StackModel.cards`. What is drawn reads `StackModel.slots`:
  the cards with the gaps among them.
- A gap closes only when no sheet is stuck to any slot (`PeelSheets.holdsSlot`), so deleting several
  cards, at once or one after another, closes all their gaps in one movement. `ui.peelLift` says how
  much of a sheet must be off its slot, and at 1 the others wait for its last corner.
- What peels: Delete and its Redo, from the stack's keys, a card's button or a script's
  `vignette://trash`, the last card included. The stack closes once its last sheet has lifted. A
  recording peels its poster. What does not peel: a Stitch and its Undo, a card past the column's
  limit, and a file something else removed from the folder. The timeline tells the stack which
  (`peels`). A card out of view, in the annotator or in a flight leaves without a sheet, and so does
  every card while the stack is not on screen.
- Undo runs the path backwards in `ui.peelUndoDuration`. Its slot opens at once and stays empty until
  the sheet lies flat on it. An Undo while the sheet is still on its way out turns it round where it
  is, at the speed it has, and a second delete does the same the other way (`PeelRun`). An Undo before
  the sheet has moved drops the sheet, since the card is still drawn under it. A file the Trash
  refuses comes back the same way while the stack is open, and slides in as a capture does otherwise.
- A closing stack turns returning sheets away and lets lifted ones leave. A change of screens drops
  every sheet (`settlePeels`) and moves the window to the stack's screen. Either way each card ends in
  its slot and no gap is left. A sheet that can't be made does not hold its gap open.
- The cards that close a gap start together, from the last corner's release, and land together. No card
  passing under the pointer takes the hover. The one that will land there takes it once, as the close
  starts (`closeGaps`), so a second click or key acts on it. The column's top fade stays at the panel's
  edge and the panel shrinks after the cards have moved, so the fade never cuts the top card.
- The folder reports a deleted file a moment later, while its sheet is in the air. The stack has no such
  card any more, so `peel` returns before it lays the column out again.
- A sheet over a slot follows it on the column's spring as the column closes up, scrolls or narrows
  beside the annotator (`ThumbnailController.followSlots`), its width included. Whatever moves the
  column must call it, or `PeelStage.scroll`, or the sheets stay behind.
- Whatever takes the last stuck sheet away without `PeelStage.letGo` must call `closeGaps`, as an Undo does.
- Under Reduce Motion, with `ui.motion` at 0, or without Metal, the card fades where it is and the gap
  closes with no motion. The fade scales by `Settings.fadeScale` (`docs/rules/motion.md`).

## No late frame

- Everything is read from the time a frame will be on screen: the sheet's shape (`PeelRun`), its place
  over a moving slot (`PeelPlace`), and how far others have moved. A late frame then shows where the
  sheet should be, not where a late start left it. Do not step any of it forward by hand.
- The sheets' frames do not wait for the main thread (`docs/adr/0045-a-peeling-cards-frames-do-not-wait-for-the-main-thread.md`).
  `PeelPlayer` draws them on `PeelRenderer.frames`, asked by a display link on a thread of its own, from
  the last `PeelScene` the main thread gave it. So whatever changes a sheet, its picture, the column's fade or the
  layer's area must end in `PeelStage.play` or `tell`, or the frames go on showing what was there before.
- `PeelStage` follows the refreshes on the main thread too, for what the stack does. A change of the
  stack that must reach the screen with a frame is a `PeelPlayer.Change`. Its frame goes back to the main thread,
  and no sheet gets another frame until Core Animation has sent both.
- A delete builds nothing on the main thread, except a badge that has no picture yet. SwiftUI draws a
  badge only there, in 1.5 to 2 ms and up to 13 ms for the first, so the stack makes the badges in view
  one at a time once every card has stopped, about a second after the last change (`badgeRest`). Any new
  change stops them and starts the wait again. A card deleted sooner has its badge drawn by the delete. The pipelines are built when the app starts, and the
  shadow textures when the stack opens (`PeelStage.ready`). The textures go with the drawing memory
  after each run of sheets, and the next run makes them again off the main thread. Pictures, meshes and textures are made
  off the main thread (`PeelMaterials`), and a wait for a drawable never holds the main thread.
- The card and its sheet change places in one transaction. The sheet is drawn flat over the card and
  waits until the display has shown it, and only then does the card stop drawing. On the way back the card draws
  again under the flat sheet, which goes some frames later. The flat sheet therefore has to match the
  resting card pixel for pixel: its picture (`PeelPicture`), its shadow and the half of its border
  outside its edge (`PeelSurround`). Its ring, circle and buttons are a copy that fades over it
  (`PeelChrome`). So is its notice, which fades with the dark behind it, since that is on the sheet. A change to how `CardView` draws a resting card needs the same change there.
- No frame holds the work of two. `PeelStage.nextFrame` runs one waiting piece at each refresh, after that
  refresh's frame is on its way, and none in a refresh where the gaps start to close. So an
  Undo opens its slots, starts the motion, shows the selection and builds the cards in turn
  (`ThumbnailController.reopen`). Put new work on it instead of adding to a frame that has some.
- A refresh draws one frame, and none when nothing in it has changed. A sheet laid down while refreshes are followed waits for the next one.
- The display links run only while a sheet is in the air or a piece waits, at the display's highest
  rate. The last frame goes with the last sheet, even while pieces wait. Half a second after the last sheet the drawing memory goes (`releaseMemory`).
  `PeelStackTests` checks that many deletes leave the GPU's memory where it started.
- The folder's listing after a delete is handled on the main thread while the sheet moves
  (`FolderWrites.listed`). The sheets wait for it only while a frame is on its way through the main thread, but the column always does. With a thousand drawings it has to stay under 2 ms, so the watcher's queue
  makes its names and keys native Swift strings, which compare without a call into Foundation. The sweep and the requests'
  `prune` look for a file's name in the listing before they do anything slower. Do not compare a bridged
  `NSString` there, and do not walk every reply once for each request. A pass over 8 ms logs `[main] slow inventory`. Keep that work cheap rather than moving it. A sweep on the watcher's queue would compare the listing with a copy of
  the drawings, which can be out of date by the time its answer arrives, and what it finds gone is deleted. Held back until
  no sheet is in the air, the work would stall the closing column or the next key instead.
- Each run of sheets logs one `[peel]` line. `start-ms`, `made-ms` and `covered-ms` count from the delete to
  the first moving frame, to the sheets being made and to the display showing them flat. `frames`, `late`
  and `longest-ms` are the sheets' frames, and `column`, `column-late` and `column-longest-ms` those of the cards that move.
  A frame counts as late only when the one before it was still moving.
  `behind-ms` is how long after the refresh it was drawn for a frame was shown, without the frames that go through the main thread.
  The display adds a steady part of its own, about the `min`. A mean about a refresh above it means frames wait in line, which `late` does not show.
  A line that forms at the start raises the `min` too, so compare the `min` between peels as well.
  `late-at` and `column-late-at` give each late frame's clock time and gap, to read beside the log's other
  lines. The column's frames are counted when SwiftUI draws them, not when the display shows them. So `column-late` can count a frame nobody could see: one in the last part of the closing spring, when the
  cards are within a hundredth of a point of their slots, or the refresh `closeGaps` waits between lifting the cards and starting the spring. The line ends with the display's rate and the GPU's time. A display that is locked or asleep shows no frame, and
  the line says `frames=0`, so read it only from an unlocked one.
- The peel is right when an unlocked 120 Hz display shows no late frame in a Release build, from a
  sheet's first moving frame until the last card rests. That has not been measured yet.
