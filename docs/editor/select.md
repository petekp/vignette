# The drawing editor: Select

Part of [the drawing editor](../editor.md), which lists its parts.

## 4. Select

### What a press hits

Hover, press and release use one rule:

| Mark | Hit when the pointer is |
|---|---|
| Rectangle, ellipse, arrow | Within the hit band of the stroke's centre line. The band is the stroke's half-width on screen plus 4 screen pt. |
| Text | Anywhere inside its tag |
| A selected rectangle or ellipse, in Select | Anywhere inside it, or within its band |
| A selected mark's handles, or a selected arrow's dots | Within the hit area, which beats every mark |

- When several marks are hit, the one whose stroke is closest wins. A note's tag beats the strokes
  under it and loses to the strokes over it.
- The empty inside of an unselected rectangle is not a hit. A press there starts a brush, and the
  Rectangle tool can draw a box inside a box.

### Hover

- The mark under the pointer gets the hover outline in Select, with a drawing tool per [section 3](tools.md),
  and while a text is being typed.
- The cursor says what a press will do. It is the I-beam over any text with the Text tool, unless
  Shift, Command or Control is held, and over any text while one is typed.

### Selecting

| Trigger | Result |
|---|---|
| Press on an unselected mark | It alone is selected, on the press |
| Click on one of several selected marks | It alone is selected, on release |
| Shift+press or Cmd+press on an unselected mark | It is added, on the press |
| Shift+click or Cmd+click on a selected mark | It is removed, on release |
| Press on empty space | The selection clears on the press |
| Drag from empty space | A brush. Marks whose outline it crosses, or that lie wholly inside it, are selected as it moves. A brush wholly inside a hollow rectangle does not select the rectangle. A brush inside a note's tag selects the note. |
| Shift held during a brush | The brush adds to the selection from before it started |
| Esc during a brush | The selection from before the brush comes back, and the editor stays open |
| Cmd+A | Every mark and pin |
| Esc with a selection and no gesture | The editor closes, or a pin's popover when one is open |
| Tab, Shift+Tab | The next or previous mark or pin, in reading order. Past the last mark, or before the first, the toolbar's controls come next ([section 9](around-the-editor.md), The toolbar). |

### Moving

| Trigger | Result |
|---|---|
| Drag a selected mark, or press a mark and drag, past 4 screen pt | The selection follows the pointer. One undo step. |
| Drag inside the frame of several selected marks | All of them move |
| Click inside the frame of several selected marks, on empty space | The selection clears |
| Shift held while moving | Locked to the axis the pointer has moved further along. Re-chosen on every move. |
| Option at the press, or pressed mid-drag | Copies move and the originals stay. Releasing Option mid-drag removes the copies. |
| Esc while moving | The marks go back to where they started, and the editor stays open |
| A mark moved past the image | It stops at the image's edge. Several marks stop together, so their arrangement holds. |
| A text with no wrap width moved to the right | It stops at the right margin, so its lines keep their breaks |
| Moving near the frame's edge while zoomed in | The view does not scroll |

### Resizing

| Trigger | Result |
|---|---|
| A single rectangle, ellipse or text is selected | A frame around its ink, four corner squares, and invisible edge handles that change the cursor. A text being typed has no handles. |
| Corner handle hit area | A 13.5 screen pt square centred on the corner |
| Edge handle hit area | A 9 screen pt strip along the whole side |
| A mark under 16 screen pt a side | All four corners, with hit areas outside the mark |
| A handle at the image's edge | Its hit area is moved inside the image, where the window ends |
| Drag a corner | Both sides change. The opposite corner stays. |
| Drag an edge | One side changes |
| Shift | Keeps the proportions |
| Option | Resizes about the centre |
| Dragging past the opposite side | The mark flips to that side |
| Dragging past the image | The dragged side stops at the image's edge |
| A single text: drag a left or right edge | Sets the wrap width. The text wraps and its height follows. The top stays. |
| A single text: drag a corner, or the top or bottom edge | Scales the whole text, font included, down to 6 pt |
| Esc while resizing | Back to the size at the start, and the editor stays open |

### A selected arrow

| Trigger | Result |
|---|---|
| Select an arrow on its own | No frame and no corners. The outline on the body and head, a dot at each end, and on a straight or bent arrow a dot in the middle. A freehand arrow has no middle dot. With other marks selected too, it has no dots. |
| Arrow dot hit area | A circle of radius 12 screen pt. The end dots beat the middle dot. |
| Drag an end dot | That end follows the pointer. Shift snaps the angle from the other end to 15° steps. A freehand arrow turns and scales about its other end, so its curve keeps its shape. |
| Drag the middle dot | The arrow curves. The bend is the pointer's distance from the line between the ends, measured on the perpendicular through its middle. No snapping. |
| The middle dot on a short arrow | Shown. It sits beside the line, clear of the end dots. |
| The dots while a dot is dragged | Stay visible |
| Option+drag an end dot | A copy of the arrow moves with the pointer, as Option-drag does anywhere |
| A curved arrow's arc | Stays inside the image. The bend stops where the arc would cross an edge. |
| A freehand arrow's curve | Moves in whole when it fits inside the image. A point dragged past an edge stops at it. |

### Keyboard on a selection

| Key | Result |
|---|---|
| Arrow keys | Move 1 pt. Two keys together move diagonally. |
| Shift+Arrow, with either Shift key | Move 10 pt |
| Holding an arrow key | Repeats. The whole hold is one undo step. |
| Arrow keys right after the editor opens | Work at once, with no click first |
| Nudging past the image | Stops at the edge |
| Delete, Backspace | Removes the selection. One undo step. |
| Cmd+D | Copies placed 10 pt right and down, kept inside the image, and selected |

### Double-click

The double-click interval is the system's setting, for editing and for zoom.

| Where | Result |
|---|---|
| A text or a selected text's handle, any tool | Typing starts with all its text selected |
| Empty space or the screenshot, in Select | Smart zoom: twice as close at that point, or back to fit from anywhere closer |
| A rectangle, ellipse or arrow | Nothing |
| A double-click that starts on empty space | The first click clears the selection |
