# The drawing editor: The drawing

Part of [the drawing editor](../editor.md), which lists its parts.

## 1. The drawing

### The screenshot

- The screenshot is the fixed background. It is not a mark. Nothing selects, moves, reorders,
  copies or crops it.
- A drawing belongs to one screenshot.
- The image's size is its size as displayed, after any orientation flag in the file. A photo added
  with `add?file=` can carry one.

### Marks

| Kind | Fields | Who makes it |
|---|---|---|
| Rectangle | frame `x y w h` | Rectangle tool, agents |
| Ellipse | frame `x y w h`. The ellipse fills the frame. | Agents |
| Arrow | start `x y`, end `x2 y2`, and `bend` or `via` when it is not straight | Arrow tool, agents. Only the Arrow tool makes `via`. |
| Text | `x y` of the tag's top-left corner, `text`, `wrap`, the widest the tag may be, or none, `size` | Text tool, agents, Cmd+V |

Every mark also has:

- `agent`, true when an agent made it, which also decides its colour (Style);
- `agentName`, on an agent's mark, the agent's name (`claude`, `codex`), which its note's badge
  shows.

Notes:

- **Order.** Marks are drawn in the order they are stored, and the last one is on top. The newest
  mark is the last one.
- **Bend.** The signed distance in px from the middle of the line between the ends to the arc,
  measured on the perpendicular. A bend under 8 pt is drawn straight.
- **Via.** A freehand arrow's points between its ends, as `[x, y]` pairs in px, in order, at most
  500. Its body is the smooth curve through the start, these points and the end: a centripetal
  Catmull-Rom spline, which never loops between two points. An arrow with `via` has no bend.
- **Text size.** `size` is the font size in pt. Dragging a text's corner scales it. An agent's text
  starts with a size set from the image's width.
- **Arrowhead.** Every arrow has one head, at its end.

### The file

[The drawing file](../drawing-file.md) has the format and the rules for reading and writing it.

### Style

- Every stroke is 3.5 pt wide and solid, with round caps and joins. Shapes have no fill.
- A mark's colour says who drew it, and nothing else decides it:

| Who | Colour |
|---|---|
| A person | Red, `#e03131` |
| An agent | Indigo, `#364fc7`, the same for every agent |

- Every mark has a 1.5 pt white edge and casts a soft shadow, so it shows on any screenshot: on a
  dark or busy one the edge separates it from the picture, and on one of its own colour the edge
  still draws its shape. `docs/mark-colour-2026-09-29.md` has the reasons.
- The toolbar has no palette, and an agent cannot choose a colour.
- These are the defaults. The tweaks panel's Marks and Notes sections change the colours, the
  stroke and edge widths, the shadows and the text style for every mark at once
  (`docs/mark-style-settings-2026-09-29.md`).

### Size

Marks are sized for their screenshot. On a capture of the whole screen they have the sizes this
document gives. On a smaller capture every size in pt is smaller by the drawing's mark scale: the
strokes, the edges, the shadows, the tags and the text. So are the editor's own steps in pt, such
as a nudge and the gap between a box and its note.

```
mark scale = min(1, max(curve, floor))
curve      = (image area / screen area) ^ (shrink / 2)
floor      = smallest note text / (new text size × screen scale × reader scale)
```

- The image and the screen are measured in screen pt, on the display the annotator opens on. So a
  capture of the whole screen gets 1 on any display, and so does an image larger than the screen.
- Area is the measure because a note has a height as well as a width. A strip 1500 by 100 pt is as
  cramped for a note as a small square.
- Shrink is `ui.markScalePower`, 0.5 by default. At 0.5 the mark scale is the square root of the
  image's width against the screen's, for an image of the screen's shape. On a 1512 by 982 pt
  screen, a 640 by 400 crop gets 0.64. At 0 marks never shrink, and at 1 a note covers the same
  share of every image.
- The floor keeps a new note's text readable to a model that resizes the image to read it, as
  `Stitch.readerScale` does. The text reaches the model at no less than `ui.smallestNoteText`,
  16 px by default. A 300 by 200 pt crop gets 0.47 from the floor. A capture on a 1x display has
  half as many px per side, so its crops hardly shrink.
- The mark scale is set when the drawing is made and written into its file. A drawing keeps it when
  its image reopens on another display and after the rule changes. Its power or floor rescales the
  open drawing at its own backing scale, which is not an undo step.
- The editor fits a small crop to a larger frame, so its marks look bigger on screen than a full
  capture's. They cover the same share of the picture as in the PNG.

[mark-scale-2026-10-27.md](../mark-scale-2026-10-27.md) has the reasons and the measurements.

### Agents' marks

`add?marks=` takes the format described in [commands.md](../commands.md). Every number is a fraction
of the image. The fractions become px when the marks arrive. A reply's marks take the same path.

An agent's text is set in SF Mono wherever it is drawn: the editor, a card, a flight and the PNG.
`TextStyle.forMark` picks the face from the mark, and every place that lays a text out asks it.
