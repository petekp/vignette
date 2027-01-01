# How a comment's popover is drawn and moves

A pin's popover in the annotator (`PinPopoverPanel`, `PinPopoverWindow`) and a live comment's note and reply (`HangingPanel`,
`HangingPopover`) share one panel, one outline and one motion (ADR 0048). Where each opens is in `pin-popover-place.md` and
`docs/live-ink-note.md`.

- `PopoverOutline` is the outline round the body and its arrow, at rest and at every step. `PopoverPanel.draw` cuts the glass,
  the content, the shadow and the light to it. Nothing else draws an outline, and the Settings demo's field uses it too.
- The arrow's tip never moves as the popover opens or closes. It stands clear of its marker by `PopoverOutline.standOff`,
  outside the ring of a selected pin (`Surroundings.ring`). A live comment's rect already has part of that (`LiveAnswerLayout.standOff`).
- `PopoverMotion` owns the shares, each on its own spring. Open and close one with `open` and `close`, and never set a share: a
  popover sent the other way in the middle keeps each spring's place and speed.
- The words must be readable no later than they were with a system popover. Two shares decide it, `seen` and `words`, and so does
  the body reaching past the last word (`along`, `away`). Measure it before changing one of those durations.
- A spring ends once what is left of it moves no edge by a fifth of a point (`Curve.still`). A longer tail redraws the glass
  while the person types.
- Glass cut to a free outline is drawn again at each step, which takes about 3 ms. So a step sets one path and lays the panel out
  once, and one that moves no point of the outline by `PopoverPanel.leastCut` cuts nothing. The panel has room to spare from the
  moment it is shown (`PopoverPanel.spare`), so a letter that starts a new line never resizes it: macOS takes about 6 ms to
  resize glass. A live comment's has room on every side of its marker (`hasRoomOnEverySide`), since it is made and shown out of
  sight before its marker's place is known.
- The log counts the frames of a live comment that grows by a line as `LiveNoteContent.fit`, and those of every opening and
  closing as `HangingPopover.motion`. The first has kept its name since a system popover held the field, so old logs compare.
- The panel has no window shadow. macOS casts that from all the window draws, the soft shadow of Liquid Glass included, and so drew
  a dark line some 10 pt below a tall popover. `PopoverShadow` casts one from the outline, outside it only.
- `PopoverLight` brings the marker's colour out along the edge, bright as the popover opens and faint once it is still. It keeps the
  arrow in sight on a dark page. A pin's popover takes its pin's colour.
- The content keeps its size and place under a layer's mask while the outline moves, since AppKit draws the labels of a view again
  when what clips it changes size. As the outline comes to within a point of the content, the mask fades the content to
  nothing at the outline (`PopoverEdgeFade`), so a passing edge never cuts a word, a picture or a button. The fade follows from where the
  outline is, so a popover sent the other way needs nothing for it. `Drawn.margin` says how far inside the body the content stays.
- A comment's prompt and target are set once, before its field takes the keys: AppKit ends and starts the editing of a field whose
  prompt changes, which takes about 3 ms. The field made ahead starts with the last comment's (`NoteAhead`).
- A pin opened again while its popover is closing turns that popover round (`PinPopoverWindow.reopen`, and `NoteAhead.takenBack`
  for a live comment), so the shape goes on with the speed it has. A new one would grow beside it. Its field's Undo starts again
  (`PopoverPanel.forgetUndo`), since its words may have been posted. A live comment's popover is known by its pin and its edge
  (`HangingPopover.isClosing`): its place is in its window's coordinates, and the place it is asked for is in the screen's.
- A live comment gives the keys back before it starts to shrink, and drops the picture that cross-fades its glass as the keys go
  (`HangingPopover.dropLook`): that picture is of the whole popover, and would stand over the smaller one.
- Glass turns flatter in one frame as its window gives up the keys, which shows most in light appearance. SwiftUI's `appearsActive` and
  `controlActiveState`, and a panel that answers `isKeyWindow` with true, change nothing about it. So a popover that closes takes that
  step before its first move. An ask that stays cross-fades over it (`HangingPopover.fadeLook`).
- The panel takes the mouse only while the pointer is on its outline (`PopoverPanel.passMouseOnClearPart`), which it works out from each
  move of the pointer and each step of its own. So a file can be dropped on the app beside it. A clear window behind the body
  (`PopoverPressCatcher`) gets what comes with no move before it. A press, as from Voice Control, is handed on whole once it ends,
  since a button and a field read the rest of a press from the app's queue. A scroll is handed on too.
- No event monitor hears a drag out of one of Vignette's own fields, such as the annotator's message field. So that clear window and the
  panel's glass are told of each drag over them (`DragWatchingView`), and words can be dropped on a comment's field from anywhere.
- A comment sent to a session closes at `PopoverMotion.leavingPace` from Return, and its marker leaves once `clearTime` has
  passed (`SentPinsTrip`), so the two never cross.
- With Reduce Motion the popover only fades, whole, over 0.12 s. A popover that goes and comes back with its pin does that too.
- A live comment's words are full white or black (`NoteLayout.wordsColor`). A system popover blends its words with its glass, which
  macOS does for no other window's glass, and `labelColor` on its own is 85 % of that.
- A panel makes no app active, and VoiceOver hears a popover. AppKit selects all the words of the first field in a window it
  shows, so the note puts the caret after them the first time it takes the keys (`LiveNotePopover.takeKeys`).
