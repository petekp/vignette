# The drawing editor: Around the editor

Part of [the drawing editor](../editor.md), which lists its parts.

## 9. Around the editor

### Opening

- An image opens fitted to the annotator's frame, with its drawing.
- The tool and the selection follow [section 3](tools.md).
- The editor opens when the card starts its flight, before the image is decoded, so it has the keys
  from the first moment. The image appears when its decode arrives.
- A press on the card while it flies in draws, as a press in the editor would. The stroke starts at
  the point of the picture that was under the pointer, then follows the pointer. It shows when the
  card lands.
- A press on the text being typed, made while the card is still flying, goes to the text. It places
  the caret, a drag selects, a double-click selects a word and a triple-click a paragraph, and Shift
  extends the selection. Such a press cannot drag selected text to move it.
- If the card turns back while the button is down, after Esc or another image opening, that press
  draws nothing.
- A second click where the card was, within a double-click's interval of the click that opened it,
  does nothing. Opening narrows the stack and can slide another card into the slot, so the second
  click would otherwise reach the app behind or open that other card. Opening with Return or a URL
  has no first click, so nothing is swallowed.

### The toolbar

- The native toolbar shows the five tools, then one of four offers: Copy alone when there is no
  session to send to and none can be started; Copy and the target with nothing chosen when none runs
  but some can be started, or when the card's unsent words were for a Codex session and Codex lists none; Copy, the target session, a message field and Send; or a message field
  and Reply on a card that names the session it came from. Copy copies the drawing and closes the
  editor.
  `docs/send-and-reply-2026-09-24.md` has the rules.
- The message field is one line in the bar. While it is typed in, it grows down past the bar's
  bottom, up to six lines, and the bar keeps its size. When growing down would bring it within 8 pt
  of the bottom of the visible screen, or of the Dock's top, it grows up out of the bar instead.
  Past six lines it scrolls.
- When the bar has a message field, the field takes the keys as the image opens, unless a key or a
  press reached the image first. Typing goes to the agent at once, and a press on the image
  gives the tool keys back. Until something is typed in a field that took the keys this way, Return
  copies, or replies on a card that names its session (with no message and the drawing as the agent
  sent it, there is nothing to reply with, and Return copies and closes as Done does), Esc closes
  the editor, or a pin's popover when one is open, Left and Right open the screenshot beside it.
  Cmd+C in any empty field copies the whole drawing.
- A tool's letter typed first into that field picks the tool and waits, as after a box is drawn
  ([section 5](typing.md)), except that a letter next puts both in the field rather than in a note.
- M or P in the editor puts the keys in the message field. Return and Cmd+Return in it send, or
  reply on a card that names its session, since typing a message is the intent to send it. Esc, or a
  click on the image, hands the keys back to the editor, and the field shrinks back to one line.
- The line Send puts in the session holds the message (`docs/request-line-2026-09-25.md`). It is
  stored with the drawing, so the image reopens with it.
- Tab goes through the marks and pins in reading order, then the bar's controls in order (the tools,
  Copy, the target, the message field, the filled button), then back to the first mark. Shift+Tab
  goes the other way. With no marks or pins, it goes round the controls. While a control has the
  focus, the editor keeps the keys, so the tool keys, Return, Cmd+Return, Esc and undo work as
  always. Tab and Space are the bar's, Left and Right do nothing, and a ring in the system's focus
  colour shows which control has it. Space presses the control, as a click does. The target opens
  its menu, which is AppKit's, so arrows and Return work in it. Tab onto the message field types in
  it, and Tab or Shift+Tab in the field goes on to the next control. A press on the image or on the
  bar takes the focus away.
- Each tool's tooltip gives its name and key, such as "Rectangle (R)". The bar draws its tooltips
  itself, under the control, or over it when the Dock is close below. One comes up after the
  pointer rests a second, and while one is up the next comes at once. The bar cannot use AppKit's
  tooltips: AppKit shows a window's tooltips only while it is key or was the last window clicked,
  and the editor's window holds the keys.
- Every control on the bar takes presses up to the bar's top and bottom edges and into the gaps
  beside it. A press anywhere on the message field, or in the bar around it, starts typing, with
  the I-beam over all of it.
- For each tool, the editor supplies an id, a label, a key and an SF Symbol:

| Tool | Key | SF Symbol |
|---|---|---|
| Select | V | `cursorarrow` |
| Rectangle | R | `rectangle` |
| Arrow | A | `arrow.up.right` |
| Text | T | `textformat` |
| Comment | C | none |

- The editor reports the active tool, and the host can set it.

### Handing the drawing to the host

- The editor hands the drawing to the host 300 ms after the last change, but not while the button is
  held.
- **Park.** The host parks the drawing for Esc, a swap, or a click outside. The editor hands it back
  at once, per [Decision 14](decisions.md). Typing ends first, per [section 5](typing.md). A drag in progress ends as if the
  button were released, so what is drawn is kept.
- A drawing with no marks, no pins and no message removes its file, unless it holds a stitch's piece
  numbers.
- The editor never hides itself. It asks the host to close, and the host's transition reducer
  decides.

### Rendering

| Output | What it is |
|---|---|
| Copy | The screenshot with its marks, at the screenshot's exact pixel size, in its colour profile and with its DPI. Resolved pins are left out, and the comments of the other pins are listed below or beside the picture. With no drawing, the host copies the original file and writes nothing. |
| Send | The same marks at the screenshot's size, even with no marks, so the image keeps its orientation and DPI. Resolved pins are left out and no comments are listed beside the picture, since the request's line carries their words. A drawing with pins also sends the picture without them. A Reply that has words and no change to the agent's own PNG renders nothing and sends that file. No file is written. The editor stays open while it renders. Once the request is stored, the card goes home without a Copied notice, and a queue opens its next card. A failed rendering sends nothing, and the drawing stays as it is. |
| Copy on a card | The same rendering for each selected card, unopened. Without a drawing it copies the file. |
| A card with a drawing, dragged out of the stack | The same rendering as Copy's. It starts when a card is hovered or pressed, one card at a time, and the PNGs of the first three cards with drawings are kept ready. The file is written when the drag begins. A card without a drawing drops its own file. |

- Renderings run off the main thread, one at a time, straight at the output size. The
  largest capture on this Mac is 3102 by 6780 px, about 85 MB as a bitmap.
- Copy puts its rendering file's path on the clipboard at once as text, promises the PNG, a TIFF and
  the file, and sends the card home. The rendering fills the promise, and a paste that comes before
  it finishes waits for it, for up to 5 seconds. The `<name>-<result-id>-annotated.png` file is
  written when the rendering finishes. Copy's rendering goes ahead of any that has not started, a Copy on a card's too.
- Every rendering but Send's is written as its own file beside its screenshot, and kept until the
  person deletes it. Copying again, deleting the source, or restarting Vignette leaves the completed
  result unchanged. The completion log gives its absolute path in a JSON `files=` array. Long source
  names are shortened.
- A rendering that fails answers `unreadable-image` or `write-failed`. After Copy or Cmd+C it
  takes the clipboard and the card's Copied notice back, and the card says "Not copied" and why. A
  card that is not on screen comes up as the lone thumbnail to say it.

### Cards and flights

- A card whose screenshot has a drawing draws the marks over its thumbnail, with the editor's
  renderer, at the card's size. A card in flight does the same, and so does the image of a card
  dragged out of the stack. Per [Decision 16](decisions.md), no preview images are stored.
- Cards, flights, stitches and dragged cards draw in the live text style and arrowhead, as the
  editor does.
- A press on a card flying anywhere but into the editor does nothing, up to its release. That is a
  card flying home, one leaving with the stack, or the pieces of a stitch. The card takes clicks
  again once it lands.
- A press on a flying card's shadow, or beside the card, reaches whatever is under it. Right-click
  and scroll on a flying card do nothing.
- [flight-press-2026-09-23.md](../flight-press-2026-09-23.md) has the measurements, and two cases in
  which a press can still pass through a flying card.

### Agents' marks

- `add?marks=` adds to a drawing without opening the editor. The marks become px, and the host
  writes the file. The command answers once the file is written, and the card appears after that.
- If the screenshot already has a drawing, the marks are added to it.
- If the screenshot is open in the editor, the marks join the open drawing as one undo step. Adding
  never waits for the editor and is never refused because of it.
- Every mark is moved inside the image. One that has nothing inside it is dropped, with a log line.
- Every agent's mark is indigo. A `color` the agent names is ignored, with one
  `[marks] color ignored` line.
- Agents' marks carry `agent` and the agent's name, so reopening never selects one and each note's
  badge names its agent.
- An agent's mark stays the agent's when the person moves or resizes it. A note whose words the
  person changes becomes theirs when typing ends: it springs to their colour and face, and its
  badge fades out.
- An agent's boxes, ellipses and arrows are drawn at the drawing's mark scale, as a person's are.
- An agent's text is sized and fitted like this:
  - Its size is 1.33% of the image's width, set in SF Mono Semibold. On a small crop that would be
    too small to read, so it is never less than the floor in [section 1](drawing.md)'s Size: 16 px as a model
    that resizes the image sees it.
  - Its tag is at most `w` wide when it has one. Without `w`, it wraps like a person's note: at
    18 em, or the room to the right edge less a 2% margin, and never in less than 15% of the width.
  - It is widened until it fits the image's height, in up to four passes.
  - It is then moved inside the image.
  - A text that still does not fit is cut at the edge and named in one
    `[marks] text too long for <name>` log line.

  [pushed-text-2026-09-19.md](../pushed-text-2026-09-19.md) has the numbers.

### Zoom

- The host owns the zoom: pinch, Cmd+scroll or Ctrl+scroll, Cmd+Plus, Cmd+Minus, Cmd+0, and the
  two-finger double tap. A plain scroll pans a zoomed-in image.
- A double-click with Select on empty space asks the host for smart zoom.
- The zoom keys and the double-click do nothing until the card has landed, a double-click on the
  flying card included.
- The editor draws at whatever zoom the host sets, per [Decision 17](decisions.md). The frame and the drawing move
  in the same frame.

### Inspecting and driving

- `[state]` has an `editor` section: whether the editor is open, the tool, each mark's type, frame
  in px and whether an agent made it, the selection, whether text is being typed, the undo and
  redo depth, and the drawing's point scale and mark scale. It never holds a text's words.
- `[annotate] loaded <ms>ms <name>` reports when the editor has the image.

### Failures

- The editor runs in the app's process, so a crash in it would take down the stack and the folder
  watcher too. Anything the editor cannot handle is logged and repaired instead. An invalid mark is
  dropped. An input the editor does not expect in the current gesture cancels the gesture.

### VoiceOver

- The canvas is named for the screenshot it shows. Tool changes and the selected mark are announced.
- Its actions are Add Pin, and Make it a comment while a box just drawn offers to become a comment.
