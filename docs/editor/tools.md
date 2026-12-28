# The drawing editor: Tools

Part of [the drawing editor](../editor.md), which lists its parts.

## 3. Tools

### Choosing a tool

| Trigger | Result |
|---|---|
| V, R, A, T, C, with or without Shift, while not typing | Select, Rectangle, Arrow, Text, Comment. Right after a box or an arrow is drawn, the next key can still make the letter the start of a note ([section 5](typing.md)). |
| Any other letter while not typing | Right after a box or an arrow is drawn, it starts a note. Otherwise M and P go to the message field ([section 6](keys-undo-and-clipboard.md)), and the rest do nothing. |
| The toolbar's buttons | The same tools |
| A new screenshot opens | Rectangle |
| A screenshot with a drawing opens | Select, with the newest mark the person drew selected. An agent's mark is never the one picked. Opened by Left or Right, nothing is selected, so the arrows go on to the next screenshot ([section 6](keys-undo-and-clipboard.md)). |
| A mark is finished | The tool stays, and the new mark is selected, per [Decision 1](decisions.md) |
| A right-click | Nothing |

The editor reports the active tool to the host whenever it changes. The toolbar shows it.

### A drawing tool over an existing mark

Per [Decision 1](decisions.md), Rectangle, Arrow and Text act on existing marks the way Select does, and draw
everywhere else. The cursor and the hover outline show which will happen before the press:

| Pointer over | Cursor | A press |
|---|---|---|
| Empty space, or the empty inside of a rectangle or ellipse, selected or not | Crosshair | Draws with the tool. A click that draws nothing clears the selection, as in Select. |
| A mark, by the hit rules in [section 4](select.md) | The arrow, and the hover outline on the mark | Selects the mark. A drag moves it. Shift adds it to the selection. The tool stays. |
| A selected mark's resize handle | That handle's resize cursor | Resizes the mark |
| A selected arrow's dot | The open hand | Drags the dot |
| Any text with the Text tool | The I-beam | A click edits it, caret at the click. A drag moves it. |

- The empty inside of a selected rectangle draws, so a second box can go inside the one just drawn.
  In Select, the same press moves the rectangle.
- An arrow cannot start on a note, because a press on its tag selects it. To draw from a note,
  start just outside its tag.

### Rectangle

| Trigger | Result |
|---|---|
| Press, then move more than 4 screen pt | A rectangle spans from the press point to the pointer, exactly |
| Drag to the left or upward | The rectangle lies on that side of the press point |
| Shift held during the drag | A square. Its side is the larger of the drag's width and height, in the pointer's quadrant. |
| Option held during the drag | Centred on the press point, twice the drag in each direction |
| Shift and Option | A centred square |
| A modifier pressed or released mid-drag | The rectangle updates at once, without a move |
| Release | The rectangle is created and selected. Creating it is one undo step. |
| Release with either side under 4 screen pt | Nothing is created |
| Click without a drag | Nothing is created, per [Decision 2](decisions.md) |
| Pointer beyond the image | The rectangle stops at the image's edge |
| Esc during the drag | The rectangle is removed, and the editor stays open |
| A tool key during the drag | The rectangle is removed, and the new tool is active |
| Cmd+Z during the drag | The rectangle is removed. Nothing else is undone. |

### A new box as a comment

A person may draw a box where a numbered comment belongs. So a box just drawn with the Rectangle
tool offers to become an area pin.

- A small hollow teardrop blooms in 4 screen pt past the corner square where the drag ended. It is
  under half a pin's size (`ui.pinOfferSize`, `ui.pinOfferGap`).
- Under the pointer it grows to a pin's full size and light, and its tooltip says "Make it a comment".
  Where it meets the corner square, the square takes the press.
- A press on it, Shift+Return or Option+Return, or VoiceOver's "Make it a comment" makes the box an
  area pin. The pin keeps the box's frame, and its teardrop sits on the corner where the drag ended.
  Its popover opens with the caret in the field. The tool stays Rectangle.
- The offer lasts as long as the wait for the box's note ([section 5](typing.md)). The next press, a key, or a
  press anywhere on the toolbar ends it, the message field included. Moving the pointer and zooming
  do not. While a tool letter is held, the offer hides, and a typed character starts the note.
- Arrows and boxes drawn earlier get no offer, and neither does a box once the drawing has 99 pins.
- The first comment posted makes the change one "Convert to Comment" undo step, and Cmd+Z gives the
  box back. Closing the popover with nothing posted puts the box back, selected. So does Cmd+Z
  before the first comment.

### Arrow

| Trigger | Result |
|---|---|
| Press, then move more than 4 screen pt | The arrow follows the pointer's path from the press point, with its head at the pointer |
| The path while drawing | Smoothed: points closer than 2 screen pt are dropped, each is averaged with its neighbours, and the curve keeps as few points as stay within 1.5 screen pt of the result |
| A path that stays within 6 screen pt of the line between its ends, or 4% of that line's length if that is more | A straight arrow. The drawing shows what the release will make. |
| Shift held while drawing | A straight arrow from the press point to the pointer, its angle snapped to 15° steps. Letting go of Shift brings the path back. |
| Release | The arrow is created and selected, as drawn. One undo step. |
| Release with a path under 8 screen pt long | Nothing is created |
| Pointer beyond the image | The path stops at the image's edge |
| Esc during the drag | The arrow is removed, and the editor stays open |
| A tool key during the drag | The arrow is removed, and the new tool is active |
| Cmd+Z during the drag | The arrow is removed. Nothing else is undone. |

### Text

| Trigger | Result |
|---|---|
| Click | A text mark starts at the click, and typing begins at once. The click is the left end of the first line and its vertical centre. |
| Press, wait 150 ms, then drag more than 24 screen pt sideways | A text mark whose wrap width is the drag's width, at least 1 em. Vertical movement is ignored. A drag brought back under 24 screen pt before the release is a click. |
| Typing ends with no text | The text mark is removed. Spaces and empty lines count as no text. |
| Esc with the Text tool active and nothing being typed | The editor closes, or a pin's popover when one is open |

Typing itself is in [section 5](typing.md).

### Ellipse

There is no ellipse tool. Ellipses come from agents. An ellipse is selected, moved, resized,
nudged, duplicated and deleted like a rectangle. It is hit on its outline.
