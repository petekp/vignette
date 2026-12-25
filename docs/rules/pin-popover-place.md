# Where a pin's popover and hover card open

- The popover is a panel of our own (`PinPopoverPanel`), since `NSPopover` centres itself on its arrow and no
  public API moves the two apart (ADR 0044). The arrow's tip stays on the teardrop's outline, at the middle
  of the side it points at. The body slides along its arrow, or gets shorter and scrolls, to stay clear.
- `PinPopoverRule` picks the place, a `PinPopoverPlace`: the side of the teardrop, where along its edge the arrow
  is, and the body's height. It is a pure value in the editor's flipped coordinates. Each candidate place gets a cost,
  a list compared from its first number on. The order as the popover opens is: cover no block and stay on the
  screen; show one comment of three lines and the field; the same with the field full; cover as little of the pin's
  own area as possible; show the whole thread; keep `ui.annotationToolbarGap` to everything. Then come the smaller
  preferences: no move as the field grows, no other pin covered, the arrow clear of a corner, and right, left, under,
  over, with the arrow at the middle.
- A long thread that would cover its own area gets shorter instead, down to one comment of three lines and a full
  field. It keeps that height while it is open (`cap`).
- What the popover never lies over (`Surroundings.blocks`): the toolbar's bar as it is drawn and its
  message box as it has grown (`AnnotatorToolbar.drawnFrames`), and the stack's column as it is drawn, each
  lone thumbnail, or the decision rail (`ThumbnailController.framesBesideEditor`). The screen is its visible frame. When no place is
  clear, it covers as little as it can. The other pins in view, and a capsule of gathered pins, count one
  each, late in the order: the popover opens beside them when a place as good is there. An open pin always has a
  teardrop of its own. The agent's title over the picture is not kept clear.
- An open popover keeps its side, and its place along the arrow, while they are clear
  (`PinPopoverRule.follow`). Beside its pin it slides first, then gets shorter. Under or over its pin it gets shorter first,
  since a slide there carries the field sideways. It changes sides only when its own has no clear place for one
  comment and the field. The working row and the "Resolved by …" line make it taller, and it finds its place for
  that height the same way.
- `PinPopoverWindow` moves it. The arrow follows the pin in the same step. The body slides on a `relayoutDuration`
  spring when its place moves further in one step than its pin and what it avoids did. While it slides it may pass
  over the bar. To change sides it fades out where it was and in on the other side.
- The panel is laid out and drawn once a step, with the rest of the refresh (`PinPopoverPanel.draw`). A Core
  Animation transaction of its own there, or `setFrame(_:display: true)`, lays the glass out two or three times in
  that step.
- The list of comments keeps its size, as tall as its rows or the screen, and so does the panel, whatever height its
  place has. A shorter place cuts the top away with a layer's mask, and the glass and the shadow are drawn round what is
  left (`PinPopoverPanel.Drawn`, `PinPopoverColumn.cut`). AppKit draws every comment's labels again whenever a view that
  clips them changes size, scrolls or gets another content inset, so avoid all three in a step. Only a list the person
  has scrolled up, or one with the keyboard on a comment, scrolls with the cut. The scroll view's inset, which lets the rows scroll until the first comment is
  clear of the cut, waits for the pointer, the keyboard or VoiceOver (`letScrollToFirst`). A comment in the part cut away shows
  no buttons and no tooltips.
- A press, a scroll and a move of the pointer over the clear part of the panel are for what is under it: the picture,
  the bar, the stack or another app. The panel ignores the mouse while the pointer is there, which it works out from
  the outline it draws (`PinPopoverPanel.watchPointer`), as the pointer moves and at each step. macOS 15 gave the panel the scrolls and
  clicks on its clear pixels, so do not count on them.
- A popover that opens, closes or changes sides grows from its arrow's tip, or shrinks to it (`ui.pinPopoverOpenFrom`).
  One that goes and comes back with its pin only fades, at its full size. While its pin is out of view but near and
  coming nearer, the hidden panel is already cut to the outline it will come back with (`PinPopoverWindow.getReady`),
  since cutting the glass takes a few milliseconds.
- A popover whose pin's point is panned or zoomed out of the picture's frame fades out, and comes back with the pin,
  with its words, its caret and, when the person was typing, the keys. The core still has it open.
  `HiddenPopoverKey` says what a key does meanwhile. No key reaches words nobody can see. While the person was typing, a
  key meant for the words first pans the picture to the pin (`EditorView.bringIntoView`), and then goes to the field.
  With unsent words, Return and Esc only bring it back, whether or not the person was typing, and so do Delete, Cmd+Z
  and Cmd+X when they were not, and Undo from the menu or the toolbar. With none, Esc closes it. The core's draft holds each word as it is typed, composed or
  waiting for the popover to come back, so whatever closes it posts them all. The map of its states is in `docs/state-machines/pin-popover.md`.
- A pin opened while it is out of view, from a list, by VoiceOver or with Shift+Return, is panned into view and its
  popover takes the keys. Opening the pin whose popover is open keeps the words in it
  (`EditorCore.openComposer`).
- `AnnotationController.moveFrame` moves the stack and the bar before it sizes the editor, so a zoom step places the
  popover by where they are in that step. The toolbar reports each move and each step of its message box
  (`onDrawnFrames`). A change of the stack or the screen reaches the popover through `EditorView.stackChanged`, before
  the editor's refit, and slides it.
- The hover card keeps to the screen beside the column as it is drawn, less `ui.annotationToolbarGap`
  (`ThumbnailController.roomBesideStack`). That room is narrower than `annotatorRoom` whenever the
  editor's frame leaves the column wider than its narrowest, so `annotatorRoom` cannot stand in for it. While the decision rail is shown, the room is the screen left of
  the rail, less the same gap (`DecisionRailPanel.shownFrame`). It is nil with no stack and no rail, and with lone
  thumbnails.
- The hover card turns away from the column as from the screen's edge. Beside the stack an open card keeps the way
  it faces across while it fits, since the column's edge moves as the picture zooms.
