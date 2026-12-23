# The drawing editor: keys, undo and the clipboard

Part of [the drawing editor](../editor.md), which lists its parts.

## 6. Keys while not typing

Keys that act on a selection are in [section 4](select.md). The rest:

| Key | Result |
|---|---|
| Esc | During a drag, brush, move or resize, cancels it. With a pin's popover open, closes the popover. Otherwise closes the editor. |
| Return | Copy: copies the drawing and closes the editor. On a card that names the session it came from, Send back to that session, which the toolbar calls Reply. With no message and the drawing as the agent sent it, there is nothing to reply with, and Return copies and closes as Done does. |
| Cmd+Return | Send to the toolbar's session, or back to the card's. Copy when there is no session to send to, and on a reply with nothing to reply with, as Return does. |
| Left, Right, with nothing selected | Opens the next older screenshot, or the next newer one, the way a click on its card does. The order is the corner's cards, without recordings. A lone thumbnail that was alone in the corner, or a screenshot opened with no stack showing, has none beside it. At either end, the Mac beeps. A held key moves on once the image before it has landed, and its repeats never beep. With Shift, Option, Cmd or Ctrl, nothing. |
| Cmd+Z | Undoes one step |
| Shift+Cmd+Z | Redoes one step |
| Cmd+Plus, Cmd+Minus, Cmd+0 | The host's zoom: in, out, back to fit |
| Cmd+C, Cmd+X, Cmd+V | Section 8 |
| M or P | Puts the keys in the toolbar's message field, when the toolbar has one |
| @ | Puts the keys in the message field and lists the sessions there, or opens the target's menu when no session is chosen. Return then keeps the session on the bar and Esc takes the `@` back, and either way you type on in the field. Nothing on a card that replies |
| Space | Presses the toolbar control that has the keyboard focus |
| Plain wheel or two-finger scroll | Pans a zoomed-in image |
| Cmd or Ctrl with a wheel or two-finger scroll | The host's zoom |
| A Command key the editor does not use, such as Cmd+W | Goes to the app. Cmd+W closes the editor, as Esc does. |
| Any other key | Nothing |

## 7. Undo and redo

[Undo and redo](../editor-undo.md) has the steps, their names, the message field's steps, and the
history kept with each screenshot.

## 8. Clipboard, paste and drop

[Clipboard, paste and drop](../editor-clipboard.md) has what Cmd+C, Cmd+X and Cmd+V do, where pasted
marks land, and what Return copies.
