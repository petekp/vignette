# The drawing editor

This is how Vignette's drawing editor behaves. The editor is written in Swift and runs in the app's
own process. `AGENTS.md` says where its rules are.

The host is the app around the editor. It is the annotator (`AnnotationController`), which opens,
parks and zooms the editor, and the rest of the app, which stores and renders its drawing.

## Summary

- The editor has five tools: Select, Rectangle, Arrow, Text and Comment. It also covers selection, typing,
  keys, undo and the clipboard.
- A drawing is a small JSON file that Vignette owns. Its geometry is in the screenshot's pixels,
  so a drawing looks the same on any display.
- Where there is a choice, the editor takes the most native, fluid option and makes it safe.
- The behaviours that matter most:
  - text wraps at the image's edge;
  - no mark leaves the image;
  - Esc cancels a drag before it closes the editor;
  - one rule decides what a click hits;
  - each Cmd+Z undoes exactly one step;
  - park answers at once, so nothing waits on the editor.

## Units

| Unit | Meaning |
|---|---|
| px | A pixel of the screenshot file. Drawings are stored in px. |
| pt | A drawing point: px divided by the drawing's point scale, per [Decision 8](editor/decisions.md). On a Retina capture of the whole screen, 1 pt is 2 px, and on a smaller capture it is fewer. Stroke width and text size are set in pt. |
| screen pt | A point on the screen. A threshold in screen pt stays the same size at any zoom. |

## Parts

Each part is a file in `docs/editor/`:

- [Decisions](editor/decisions.md): the choices behind the editor, each with its reason.
- [1. The drawing](editor/drawing.md): the screenshot, marks, the file, style, size and agents' marks.
- [2. Look](editor/look.md): how each mark, the selection, the handles, the caret and the cursors
  look.
- [3. Tools](editor/tools.md): choosing a tool, and each tool, a new box as a comment included.
- [4. Select](editor/select.md): what a press hits, hover, selecting, moving, resizing, a selected
  arrow, keys on a selection and double-click.
- [5. Typing text](editor/typing.md): starting and ending, keys while typing, a box's or an arrow's
  note, how a text grows.
- [6. Keys while not typing, 7. Undo and redo, 8. Clipboard, paste and drop](editor/keys-undo-and-clipboard.md).
- [9. Around the editor](editor/around-the-editor.md): opening, the toolbar, handing the drawing to
  the host, rendering, cards and flights, agents' marks, zoom, inspecting, failures and VoiceOver.

## 10. Later

- **Sizes from the capturing display.** [Decision 8](editor/decisions.md) takes the point scale from the annotator's
  display. Recording the capturing display's scale when the file arrives would be exact on a Mac
  with displays of different scales.
- **Attaching arrows.** Revisit if people expect an arrow to follow the box it points at, per
  [Decision 3](editor/decisions.md). The tip would still land exactly where the pointer was released.
- **Snapping.** Revisit per [Decision 11](editor/decisions.md).
