# The pin popover and the hover card

How a pin's popover shows its comments, and the card a pin opens under the pointer. The rest of
the pins' rules are in `pins.md`.

- The popover's comments are in the system's face, an agent's as a person's. The popover's fonts are macOS text
  styles the tweaks name, so they follow the system's text size. Only the pin's teardrop and its hover
  card wear the pin's colour. The field's placeholder names no session: the toolbar's Send target and
  the working row do.
- A posted comment's tag glows, and light moves through its letters while the session it went to works on that
  comment (`CommentWordsView`). `TagLight` is the light: its waves only advance and its parts follow springs, so it
  has no loop point and can turn round at any moment. Turn it with `turn(on:)`, and never set or restart it. Layers
  draw the tag's letters and its glow, and the row's label leaves those letters clear, so draw them nowhere else. Every
  frame changes only the gradients' colours: that took less time than drawing the word again (`TagLayers`). The light
  stops while the popover is out of sight. With Reduce Motion, or `ui.motion` at 0, the tag fades to one even,
  brighter level. A resolved pin's tags, and the field's, have no glow and no light.
- What is highlighted in the field is what sends the comment. `CommentTarget.tags` finds the tags, and
  `live-comments.md` says what counts as one and which session it tags. With no session (`PinLiveComments.session` nil) nothing is highlighted or offered.
  A posted comment is highlighted by the session it went to, so a change of the bar leaves it alone.
- After an `@` that tags the session, the field offers the rest of its name, in the tag's look at
  `ui.pinTagOfferOpacity` of its colour (`CommentTarget.completion`, `ComposerEditor`). The name is the
  session's as the bar shows it, then the agent's, so "@cl" with tw-fade on the bar still offers "Claude". A
  card that offers Reply does the same with the session it came from. The `@` names one session and opens no list, so it does not use the
  message field's search (`session-search.md`). Typing the name matches
  along, in any case, and any other character drops the offer. Tab accepts it, with a space after it, and
  Return accepts it and posts. Space accepts it at the start of the comment, unless the name itself goes on with a
  space, as "fix comments" does after "@fix". It drops it after other words, where an `@` may be the person's own, as in "wraps @ 390px". Backspace takes the offer first
  and leaves the `@`. Every other way of posting accepts it too: the post button, ⌘Return, the ✓, Esc, and
  whatever closes the popover or edits another comment, since the `@` is highlighted. For those last the
  core holds the words with the name accepted (`EditorCore.Composer.offered`). The caret moving, the field
  losing the focus and an input method composing drop it. Deleting, undo and loading a comment to edit offer nothing.
- When the session on the bar changes, its name takes the offered one's place. An `@` typed before the bar had
  its session is offered the name then. Both happen only while the caret is where typing left it
  (`ComposerEditor.session`), and the core learns the new words a turn later (`PinPopover.offerChanged`).
- The offered name is laid out in the field editor's text after the caret, but it is not one of the comment's words. Read the
  words from `ComposerField.words`, never `stringValue`, which holds the offer while the field is
  edited.
- Every change inside the popover moves, on springs that settle in `ui.pinPopoverDuration`, which
  the motion setting scales (`PinPopoverColumn`). The field growing or losing a line eases out
  instead, on whole points (`PinPopoverColumn.Growth`), since AppKit puts a window on whole points. Words that change in place fade out over what replaces them (`PopoverFade`),
  except a placeholder the field's words had hidden, which changes at once.
- Each comment in the popover has its own Delete, for the person's and an agent's alike. It is one
  "Delete" undo step, and the pin goes with its only comment.
- When the editor lands on a screenshot with numbered pins, the lowest-numbered open pin's popover
  opens (`ComposerInput.openFirst`, from `AnnotationController.landed`), unless a popover, a drag or
  typing is under way, or every pin is resolved. It does not select the pin, and it opens without the keys
  (`Composer.takesKeys` false; the panel is ordered in without becoming key). So
  the tool letters, Delete and the arrows act on the drawing as they would with no popover. The
  field takes the keys when the person clicks into it, and when they act on the popover in a way that
  makes the core's `Composer.takesKeys` true: a click on a comment to edit it, a Delete, a Resolve or
  Reopen, or the pin opened again with a click, Return or a list (`PinPopover.update`). Esc closes an open popover before it closes
  the editor, on the picture and in a message field with nothing to keep (`AnnotationController.escInField`).
- In the editor, the pointer resting on a pin with a number for `ui.pinHoverWait` opens its card
  (`PinHoverCard`), while no popover, menu or drag is under way, so a pointer that only crosses a pin
  opens none. The wait is a dwell time, which the motion setting leaves alone. A press on the card is a press on its pin's teardrop, which the card
  covers: a click opens the popover with any tool and a drag moves the pin. The card stays while the pointer is on the pin or on the card,
  and goes back into its teardrop when it leaves both. A pin that was clicked grows no card again
  until the pointer has left it (`EditorPinUI.pressedPin`), so closing its popover does not bring the
  card straight back. The card shows the avatar of the last comment's writer, that comment on two lines at
  most, and the reply count, and nothing else. VoiceOver reads the pin instead of the card.
