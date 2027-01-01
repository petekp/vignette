# Live ink: a comment's box under the hand

The person selects, moves and resizes the box of an unsent comment. The rules are in `docs/live-ink-boxes.md`. What becomes of the pins
and of Undo's steps is in [live-ink-pins](live-ink-pins.md).

### LiveBoxHand

Owner: `LiveBoxHand.swift`, held as `LiveInk.boxes` and driven by `LiveInk+Box.swift` and `LiveInk+BoxMotion.swift`. Tests: `LiveInkBoxTests`, `LiveBoxTests`.

**States**: free (`selected` nil), selected, pressed (`drag` set, `isMoving` false), dragging (`isMoving`). Beside them, `tap`: on while an unsent
comment is in sight and live ink is not inking.

**Transitions**

| State | Event | Next state | Effects |
|---|---|---|---|
| free, selected | a press the tap takes on a box | pressed | the comment opens if it is not open, its field takes the keys, its box is selected |
| free, selected | a press on a box that cannot move | selected | the same, with no handles and no drag |
| selected | the second press of a double click | pressed, not selected | the caret is in the words |
| pressed | a move of less than 3 pt | pressed | nothing |
| pressed | a move of 3 pt | dragging | the box goes with the pointer |
| pressed | the release | selected | nothing |
| dragging | the release | selected | one step of Undo when the place changed, and the picture is due |
| dragging | Esc | selected | the box goes back, with no step |
| dragging | its window moves or goes, the stack or the annotator opens, the tap is turned off, a send | selected, or free with the field closed | as at the release, where the box is |
| selected | an arrow key | selected | the box moves, or its side away from the marker with Option |
| selected | any other key but Return, Tab and Esc | free | the key goes to the words |
| selected | the field loses the keys, closes or goes to another comment | free | the handles shrink away |

**Invariants**

- A box is dragged only while its comment is unsent and in sight. Checked by: `mayDrag`, before each wait of the main run loop.
- A drag leaves the words as they are. Checked by: `LiveInkBoxTests`.
- A drag is one step of Undo, and none when the box is back where it began. Checked by: `LiveInkBoxTests`.
- The place that is sent is the one the box was left at. Checked by: `settleBoxes` before each ask, and `LiveCapturedInkTests` for which picture stands in.

**Late and concurrent answers**

- A release the tap never heard: the drag ends 0.3 s after the button is up, and a press with no drag is forgotten after as long.
- A Return that waited for words, or a send as the person stops talking, in a drag: it waits for the release (`whenHandLetsGo`).
- A picture still being taken when the box moves: it is cancelled and taken again, so that Return waits for one reading of the text and not for each. The newest finished
  one stands by, drawn again at the new place, for a window that can no longer be pictured (`Prepared.done`).
- Esc in a drag drops a Return that waited for the hand. A Return in the drag sends once, also when another waited.
- A window that closes while its comment is sent or deleted: the box comes back where it was and cannot be moved (`LiveBoxHand.stranded`).
- A window that hides and then closes: the comment hangs from where its box is then, and not from where the comment opened.
