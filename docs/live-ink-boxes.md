# Live ink: a comment's box under the hand

An unsent live comment's box can be selected, moved and resized, and the comment sends the place where the person left it.
The rest of live ink's rules, and which file owns which part, are in `docs/live-ink.md`.

## Which presses are the box's

- `LiveBoxTap` takes the left button's presses on a box before the app under it hears them, with the drags and the release
  that follow. It is on only while an unsent comment is in sight and live ink is not inking, which has a tap of its own.
  macOS makes one only for an app trusted for Accessibility. Without it, or when macOS refuses it, a press goes to the app. Once the app is
  trusted, `followBoxes` asks again every second (`LiveBoxHand.mayAskForTap`).
- A box's line, its corners and its marker always belong to Vignette. Its inside does only while its comment has the keys, so a
  click in the page under an older comment works as it does anywhere (`LiveBox.part`). The marker wins over the corner it stands on.
- The press is the app's when another window, a popover, a prompt of macOS's, or the Dock or menu bar is over the box there
  (`LiveBoxTap.owner`). While a menu is open anywhere the press only closes the menu. A right click, a Control-click and
  scrolling always go to the app.
- Where boxes overlap, the open comment's is first, then the newest. Another comment's line or marker opens that comment.
- An answer's shape that a click picked can be selected, but not moved. A comment whose window closed stays where it is.
- The tap keeps a press until the button is up. Live ink's own tap takes the release of a press that the chord went down in, so a press
  whose release never came is let go of after 0.3 s (`LiveInk.forgetsLostPress`).

## Selected

- A press selects the box. Its handles show, the popover keeps its words and does not dim, and letters, Delete and Paste go to the words.
  A double click puts the caret back in the words, where it was.
- The selection ends as the field loses the keys, closes or goes to another comment.
- An arrow key moves a selected box by 1 pt, and by 10 with Shift. With Option it moves the side away from the marker.
- A press with an `@` list open closes the list, and text being composed is confirmed. Neither loses a letter.

## Dragging

- A drag begins once the press has moved 3 pt. Where the box goes depends only on where the drag began and where the
  pointer is (`LiveBoxDrag`), so no step adds up an error.
- The marker and the inside move the box whole. A side or a corner resizes it, down to 24 pt.
- A box stays inside its window, and one on no window inside its display. Past a limit it gives a little, at most 9 pt.
- While the only picture of a comment shows a menu, which cannot be taken again, the box moves inside that picture, and the other comments in
  it stay free (`LiveCapturedInk.room`).
- Esc puts the box back. The drag ends where the box is when its window moves or goes, the stack or the annotator opens, or the tap is turned off.
- A comment is never sent in the middle of a drag's step: Return ends the drag where the box is (`LiveInk.settleBoxes`), and a send that
  waited for words waits for the hand too (`whenHandLetsGo`).

## What is sent

- 0.3 s after a box comes to rest, and before any send, the picture is taken again (`LiveInk.takePictureOfMoved`). A picture with an older place in it stands in
  only when the place is the same or it can be drawn again from that capture.
- A picture that cannot be taken again is drawn again with the boxes where the person put them (`redrawLastPicture`).

## Motion

- `LiveBoxMotion` owns how a box looks between two places: the handles, the lift, how far it gives past a limit, and the popover's way
  behind the marker. Everything in it is a spring that keeps its speed when its target changes, and it steps on live ink's clock.
- The line is under the pointer at every step. Only what a drag jumped by, the 3 pt and an Undo, is caught up with on a spring.
- The popover follows the marker in 0.16 s with no bounce. It never covers the marker, and its arrow stays on it.
- The pointer over a box lights its line half as far as a selection does (`LiveBoxMotion.pointedLight`) and raises its marker. A click adds no light of its own.
- A sent comment's handles go on shrinking in the flight (`SentPinsFlight.boxes`).
- With Reduce Motion the box goes with the pointer, nothing springs and nothing gives.
- The resize pointer is held as the Comment cursor is (`LiveInkCursor`), which needs the private `SetsCursorInBackground`.
  macOS does not tell Vignette of every move over another app, so Vignette also looks where it is every 0.15 s while a box can be taken hold of (`lookWherePointerIs`).
- While a popover goes along with its box, `LiveWindows` puts off its look at the windows ten times a second until the popover has stood still
  for 0.05 s. macOS has a read of the window list wait until the popover's last move is on the screen, up to a whole refresh, and a read on
  another thread held the main one up for 0.5 s. Accessibility still says at once when the window moves or changes size, and the look is not put
  off when some window's app does not say (`tellsOfMoves`). A window that closes on its own during an unbroken drag is noticed as the hand pauses or
  lets go, and the windows are looked at afresh before the picture of the new place is taken (`takePictureOfMoved`).

`[state] liveInk.box` says whether the tap is on, which comment is selected, dragged and pointed at, and which can move. Each drag logs
`[live-ink] box moved|resized|put back pin=<n>`, and `[frames] live-box` counts its frames.
`Tests/LiveBoxTests.swift` holds the geometry, whose press it is and the motion. `Tests/LiveInkBoxTests.swift` holds the drag, its words, and Undo.
