# The annotator's toolbar

Where Send starts is in `send-start.md`, and the target and its menu are in `session-menu.md`.

- The toolbar is a native panel (`AnnotatorToolbar.swift`) one level above the flight layer. It is not the annotator window's child, since AppKit keeps a child window at its
  parent's level. The destination Send was pressed for travels in the editor's send effect (`EditorCore.Effect.send(_:to:)`), so a press the editor
  ignores, as while it closes, leaves nothing for the next image. A key's send carries no
  destination and goes where the bar's filled button sends.
  What the bar offers for the open image, and so what Return and Cmd+Return do, is `ToolbarOffer` (`finishes`).
  Reply is unavailable while there is no message and the drawing is exactly what the agent sent
  (`Model.nothingToReply`, `Model.drawingAsSent`, which the editor's `onChange` updates on every
  change). Return and Cmd+Return then copy and close as Done does (`AppDelegate.sendDrawing`). A press on a button
  leaves the keys with the editor (`ToolbarPanel`). The message field takes them on its own once the
  image's window is up, when no key or press has reached the editor yet
  (`AnnotationController.offerTyping`), so typing goes to the agent at once. On the image, Return never sends to a session Vignette
  picked. In the message field Return sends, as in a chat app, with the target beside it. Send shows ⌘↩ even then, because a hint that changed with the focus would change the button's width and move the bar. A field
  that took the keys on its own, empty or as it opened, asks nothing to send, so
  Return and Esc do what they do on the image (`Model.fieldUntouched`, `fieldReturn`, `fieldEscCloses`). A
  pick ends that (`Model.pick`).
  Only the view that holds the field answers an ask for it (`Model.messageAsks`): the bar's, or the rail's while
  `Model.decides`. The rail's view outlives its card, and when it answered too, the bar's field lost the focus. Esc that no view
  of a panel took goes to the editor as one on the image does, and `[annotate] esc reached the bar` or `the rail` is
  logged: a panel that has the keys with no field typed in is a fault.
  The bar's view is as wide as the screen and never changes size, so a bar changing width is not laid out for a new
  size of its window. The panel shows the whole view while the bar changes width (`widen`), and half a second later
  it is trimmed to the bar. macOS's window screenshot stays on the window it marked while the pointer is within that
  window's frame, so a panel left wide would be taken in place of the picture.
  `[state] annotator.toolbar` is the bar's frame with its padding, or null when it is off screen.
  Tab goes from the last mark to the bar's controls and back (`AnnotatorToolbar.enter`, `move`,
  `EditorView.enterCanvas`). While a control has the focus the editor keeps the keys and hands Tab
  and Space to the bar (`EditorView.takesKey`), except in the message field and, while
  a session is searched with `@`, in the control's own field (`SearchField`), where the bar's panel
  has them and takes Tab first (`ToolbarPanel.sendEvent`). `[state] annotator.toolbarFocus` names
  the focused control, and `annotator.toolbarKey` says whether the bar's panel has the keys. The
  bar draws its own tooltips (`TipSpot`, `TipLabel`): AppKit shows a window's tooltips only while
  it is key or was the last one clicked; `allowsToolTipsWhenApplicationIsInactive` did not help.
- While a pin has a number, the Comment tool wears a badge on its top right corner (`PinBadge`)
  that counts the open pins (`Model.openPinCount`), or shows a checkmark once every pin is
  resolved. The editor reports the counts through `EditorPinUI.onCount`, which sets
  `Model.pinCount`. A press on the Comment
  tool while it is the active tool, or Space on it then, lists every pin under it a turn later
  (`Model.listsPins`, `AnnotatorToolbar.press`, `showPins`, `onPins`, `EditorView.showPinList`),
  as the target's menu opens from Space. A press held on it for `AnnotatorToolbar.pinListHold`
  lists them too, whichever tool is active (`holdForPins`). `docs/rules/pins-in-the-editor.md` says what a
  pick does.
