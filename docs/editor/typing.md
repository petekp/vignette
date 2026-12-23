# The drawing editor: Typing text

Part of [the drawing editor](../editor.md), which lists its parts.

## 5. Typing text

### Starting and ending

| Trigger | Result |
|---|---|
| Text tool click or drag | Typing starts in the new text |
| A character typed right after drawing a box or an arrow | Typing starts in a note for that mark, with that character. An @ lists the sessions instead, where the bar can send to one |
| Double-click a text or its handle | Typing starts, all text selected |
| Text tool click on a text | Typing starts, caret at the click |
| Shift+Return or Option+Return with one text selected | Typing starts, all text selected |
| Shift+Return or Option+Return right after drawing a box | The box becomes an area pin, its popover open ([section 3](tools.md)) |
| While typing, click another text | Typing moves there, caret at the click. A drag moves it. |
| While typing, click anywhere else | Typing ends, and the click acts as usual |
| Return | Typing ends. The text stays selected. |
| Cmd+Return | Typing ends, then what Cmd+Return does in [section 6](keys-undo-and-clipboard.md) |
| Esc | Typing ends and the text is kept. A second Esc closes the editor. |
| A toolbar tool button | Typing ends |
| Copy in the toolbar | The typed text is in the PNG |
| Send | Typing ends first, then the drawing is rendered |
| The host parks the drawing while text is being typed | Typing ends first, so an empty text is removed |

### Keys while typing

| Key | Result |
|---|---|
| Letters, digits, punctuation, Space | Typed. V, R, A, T and C do not switch tools. |
| Shift+Return, Option+Return | A new line |
| Return during an input-method composition, such as Japanese | Confirms the composition, and typing continues |
| Tab | A tab at the caret |
| Arrow keys, with Shift, Option or Cmd | Move the caret and extend the selection. They never move the mark. |
| Delete, Option+Delete, Cmd+Delete | Delete characters, words, lines. Never the mark. |
| Cmd+A | All the text in this mark |
| Cmd+Z, Shift+Cmd+Z | Undo and redo typing within this session. At the session's start, Cmd+Z does nothing. |
| Cmd+C, Cmd+X, Cmd+V | The text clipboard. Paste inserts plain text and keeps its lines as pasted. |
| Cmd+B, Cmd+I, Cmd+U and other formatting keys | Nothing. The text is plain. |
| Cmd+Plus, Cmd+Minus, Cmd+0 | The host's zoom |

- Notes on screenshots often hold code and names. So there is no spell-check, no autocorrect, no
  inline prediction, no Writing Tools, and no automatic replacement of quotes, dashes, links or text
  shortcuts. What is typed is what is drawn.

### A note for a box or an arrow

Most boxes and arrows get a short note, so typing right after drawing one starts it. There is no
switch to the Text tool and no click to place it.

- The note starts on the first character typed after the Rectangle tool draws a box, or the Arrow
  tool an arrow. The mark must still be the selection. A press, a press anywhere on the toolbar or
  any other key ends the wait. Moving the pointer and zooming do not.
- The tool stays as it was, so the next mark and its note work the same way.
- V, R, A, T and C still pick their tools, and the next key decides. A press keeps the new tool, so
  A and a drag draws an arrow. A character makes the tool letter the note's first letter, and the
  tool goes back to what it was. So a note can start with "the" or "add". With Option, Command or
  Control, the next key keeps the new tool.
- A space as the first key starts nothing. A key held with Command or Control keeps its meaning.
- A box's note goes 8 pt past its stroke. The first side with room wins:
  1. The right, when there is room for a few words: 15% of the image's width and six times the
     text size. The first line starts level with the box's top. Beside a box shorter than a line,
     it is centred on the box.
  2. Below, at the box's left edge.
  3. Above, where the note grows upward, away from the box.
  4. Inside the box's top left corner.
- An arrow's note sits on the arrow's line, carried back past its tail. The tail lies one stroke
  width inside the tag's edge, so the arrow runs straight out of the note to what it points at. As
  the note grows, the tag moves out along that line. A tag that would leave the image moves inside
  it, and the tail may then be off its edge.
- From there the note grows, shrinks and wraps like any text. A box's note keeps the edge that
  faces the box where it started. A note wraps at its room or at 18 em, whichever is narrower,
  rather than cross its mark. Opened again later, a note grows to the right like any other text.
- The note and its typing are one undo step, as with the Text tool.
- The keys reach the text as typed, so an input method or a dead key composes as usual.

### How a text grows

- A text without a wrap width wraps at 18 em. Where the room to the image's right edge, less a
  margin of 2% of the image's width, is narrower than that, the text first gets smaller as it is
  typed, until an 18 em tag fits the room, and then wraps. It also gets smaller to stay above the
  image's bottom. So a note on a small screenshot does not fill it after a few words.
- It stops at half the new-text size, 8.5 pt by default. Agents' texts use the same margin.
- Deleting words brings it back up, never past the size it had when typing began. A text with a
  wrap width keeps its size and wraps in that width.
- A text that starts with less than 15% of the image's width to its right moves left as it grows,
  instead of wrapping into a narrow column.
- When the text's bottom would pass the image's bottom, the text moves up.
- A text wider or taller than the whole image keeps its start showing.
- The caret stays in view while typing. When the picture is magnified past the frame, the view
  moves just far enough to show the caret with a line's height of room, as a text view scrolls to
  its caret. The words still wrap at the image's edge, not the frame's.
- Dragging a text's side edge sets a wrap width. That width is also held inside the image.

### Undo around typing

- Creating a text and its first typing session are one undo step.
- Each later typing session is one undo step, which puts back the text as it was before.
- A session that changes nothing adds no step.
