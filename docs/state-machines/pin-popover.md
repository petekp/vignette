# The open pin's popover

Whether the core has a pin open is the core's own state, `composer`
([editor-core](editor-core.md)). This is its panel. The rules are in `docs/rules/pin-popover-place.md`.

### PinPopoverWindow and the keys of a hidden popover (implicit)

Owner: `PinPopoverWindow.swift`, `PinPopover.swift`, `EditorView+PinPopover.swift`. Tests:
`EditorPinPopoverTests`, `PinPopoverPlaceTests`, `PinPopoverTests`.

**States**: `PinPopoverWindow.isOpen`, `isAway` (its pin's point is out of the picture's frame), and
`PinPopover.keysOnReturn` (`stay`, `typingGoesOn`, `wereAskedFor`), `waitingKeys` and `keyWatch`. Together: closed;
shown, typing (the panel is key); shown, not typing; away, was typing (`typesOnReturn`, any `keysOnReturn` but `stay`);
away, was not typing.

**Transitions**

| From | Event | To | Effect |
| --- | --- | --- | --- |
| closed | `open`, the pin in view | shown | Grows out of its pin. The field takes the keys when `Composer.takesKeys`. |
| closed | `open`, the pin out of view | away | The view pans to the pin, which brings it back. `keysOnReturn` is `wereAskedFor` when `Composer.takesKeys`. |
| shown | the pin leaves the frame | away | Fades out at its full size. VoiceOver hears it. The field stays as it is, with its caret and undo. The editor's window takes the keys if the panel had them, and `keysOnReturn` is then `typingGoesOn`. |
| away | the pin is near and comes nearer | away | The hidden panel is cut to the outline it will come back with. |
| away | the pin comes back | shown | Fades in, at its full size once it has been shown. VoiceOver hears it. The field takes the keys, then each of `waitingKeys`, on `wereAskedFor`, and on `typingGoesOn` when the editor's window is key. Otherwise the words of `waitingKeys` are put in the field. |
| away | its pin is opened again (`Composer.reopened`) | away | `keysOnReturn` is `wereAskedFor`. Pans to the pin. |
| away, was typing | another of the app's windows becomes key | away, was not typing | |
| away | a key meant for the words (`HiddenPopoverKey.typesIn`) | away | Pans to the pin. The key joins `waitingKeys`, and the core's draft takes its words. |
| away | the core posts the draft while keys wait, such as by Resolve | away | `waitingKeys` empties: its words went with the post. |
| away | Undo or Redo from the menu or the toolbar, with unsent words | away | Pans to the pin and undoes nothing (`bringsBackUnsentWords`). |
| away | Return or Esc with unsent words, or Delete, Cmd+Z or Cmd+X with some when the person was not typing | away | Pans to the pin. The key does nothing else. |
| away | Esc with none | closed | `composer(.close)`. The key also does what it does on the picture when the person was not typing. |
| any | the core closes the composer | closing, then closed | Shrinks into its pin where it is on the screen. The core posts the draft. |
| closing | the same pin is opened, with the popover on the side and at the point it closes at | shown | `reopen`: the shape turns round with the speed it has, and takes the pin's comments as they are now. Elsewhere, or once it has gone, a new popover opens. |

**Invariants**

- The panel is not key while away. Checked by: `EditorPinPopoverTests`.
- Words typed while away are in the core's draft, and only closing the popover posts them. Checked by: `EditorPinPopoverTests`.
- The arrow's tip is just clear of the teardrop wherever the popover belongs. Checked by: `PinPopoverPlaceTests`. While it fades to
  change sides the tip stays there, from the step that changed them, or where it was once the frame has cut that
  side away. Checked by: `EditorPinPopoverTests` for the step that changes sides.
- The panel takes no press while away or closing (`PinPopoverPanel.sendEvent`). Checked by: nothing.
- While shown, the panel ignores the mouse (`ignoresMouseEvents`) exactly while the pointer is on its clear part, save during a
  drag that began on it. Set either way, that flag overrides the pixels (`docs/adr/0012-presses-follow-the-pixels.md`), so `Drawn.covers` decides,
  not the pixels. Checked by: `PinPopoverTests`. It stays set once the popover closes for good.
- `keyWatch` is set only while away. Checked by: nothing.

**Late and concurrent answers**

- A pin that leaves the frame during the fade in, or comes back during the fade out: the fade turns round from
  where it is.
- The toolbar and the stack report a move while the popover is closing: `PinPopoverWindow` places nothing once closed.
