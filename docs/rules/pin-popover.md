# The pin popover and the hover card

How a pin's popover shows its comments, and the card a pin opens under the pointer. The rest of
the pins' rules are in `pins.md`.

- The popover's comments are in the system's face, an agent's as a person's. Each starts with a line
  holding its writer's avatar, the one the hover card shows (`PinHoverCard.paint`, `Pin.Comment.writer`),
  their name in the label colour, "You" or the agent's capitalized, and, `ui.pinTimeGap` after the name,
  how long ago they wrote, in the small words' colour. The comment's words start `ui.pinWordsGap` under the
  name, so the avatar's size does not move them. The time is said as of when the popover opened and holds still while it is
  open; a comment with no time (`Pin.Comment.at`) shows none. The words, separators, the working row's words
  (its avatar sits in the avatar column) and a resolved pin's "Resolved by …" line start at the name's left edge. So do the field's words and its placeholder while any
  of those rows is shown. The capsule then starts left of that edge by as much as its words are inset inside it, though
  never left of the popover content's edge (`PinPopover.capsuleIndent`). While none is, on a new pin, the capsule starts at the popover content's left edge, so its left
  margin matches its right, since the avatars' column is empty (`PinPopover.showComposerIndent`, called from
  `showComments`). When the first comment posts, or the last one goes, the capsule's edge moves on the popover's
  springs with the rows, and the field's width with it, so the words wrap where its width says. The field
  fits its words again once the capsule settles, since the words being edited wrap at the field's laid-out width. The person's avatar is their macOS
  account picture (`CBIdentity`), or their initial on their pins' blue (`PinStyle.personColor`) when the account has none.
  An agent's is what its pin wears (`PinFace`) on its pin's colour: its logo, the first letter of its
  name, or `Agent.fallbackSymbol` when it gave no name, in the words' colour and at the pin's
  `ui.pinLogoSize`, as Claude's white logo on orange. Codex's is its black logo on a white
  circle (`Agent.oneColourAvatar`), `ui.pinOneColourLogoSize` of the circle across, larger than the
  pin's share since nothing but the logo shows on the white. The popover's fonts are macOS text styles
  the tweaks name, so they follow the system's text size: the name in `ui.pinNameTextStyle` at
  `ui.pinNameWeight`, the words and the field in `ui.pinWordsTextStyle`, and the time, a delivery's
  status and note and the "Resolved by …" line in `ui.pinDetailTextStyle` (`UITweaks.pinNameFont`,
  `pinWordsFont`, `pinDetailFont`). Those small words, the agent at work and the hover card's time and replies are the
  small words' colour: the secondary label colour at `ui.pinDetailOpacity` of its opacity, resolved in plain
  Aqua or Dark Aqua (`UITweaks.pinDetailColor`). In the popover content's vibrant appearance that colour
  resolves to an opaque grey, which an opacity cannot dim, so the card and the popover draw the same translucent colour. The popover is
  a panel of our own that looks like macOS's (ADR 0044): Liquid Glass, or the popover material before macOS 26, cut
  to one outline round the body and the arrow (`PinPopoverGlass`, `PinPopoverOutline`). The outline has a system
  popover's measures, `ui.pinPopoverArrow` and `ui.pinPopoverCorner`, and the window's shadow follows it. Only
  the pin's teardrop and its hover card wear the pin's colour. The field is a capsule with no edge,
  filled with the system's tertiary fill, the fill macOS gives an input field, so it reads as a place
  to type and sits in the glass with little contrast (`ComposerCapsule`). The popover's content has a
  vibrant appearance, in which that fill resolves opaque, near-black in Dark Mode. So the capsule resolves
  it in plain Aqua or Dark Aqua, translucent black or white. The post button sits inside the capsule's trailing end, `ui.pinFieldPadding` from its edge. Its placeholder is in the
  field's font and the secondary label colour: "Reply" on a pin with comments, "Comment" on a new
  pin, and "Reply to reopen" on a resolved one. On an open draft pin, one no agent is in, it adds the
  tag that sends a comment at once, as "Comment, or @ to send now" (`PinLiveComments.offersTag`,
  `live-comments.md`). It names no session: the toolbar's Send target and the working row do. The post button is centred on the field's last line
  (`PinPopover.composerRow`), so one line of words, the placeholder and the caret sit on the
  capsule's centre line with the button. The field grows a line at a time as its words wrap, measured
  from the field editor's layout while it is edited, up to `ui.pinComposerLines` lines, past which
  it scrolls (`PinPopover.wrappedHeight`). Its words hold still while it grows: the field is edited in
  a field editor of its own, which does not scroll to the caret while the field grows to show all the
  words (`ComposerEditor`). AppKit's would scroll the words up a line and back down as the field grew.
- What is highlighted in the field is what sends the comment. Each tag `CommentTarget.tags` finds is at
  `ui.pinTagWeight` in the accent colour, and every other word is plain (`CommentWords`). In dark appearance
  the accent colour is blended toward white by `ui.pinTagDarkLift`, since the plain one has too little
  contrast there (`CommentWords.tagColor`). The post button keeps the plain accent colour. An `@` that
  stops counting as the person types on loses its highlight. The person's posted comments show their
  tags the same way, in the words' own muted colour on a resolved pin. The agent is the
  one of the session picked by hand in the bar, else of the session the comment would go to
  (`live-comments.md`). With neither (`PinLiveComments.agent` nil) nothing is highlighted or offered.
- After an `@` that tags the agent, the field offers the rest of the agent's name, in the tag's look at
  `ui.pinTagOfferOpacity` of its colour (`CommentTarget.completion`, `ComposerEditor`). Typing the name matches
  along, in any case, and any other character drops the offer. Tab accepts it, with a space after it, and
  Return accepts it and posts. Space accepts it at the start of the comment, and drops it after other
  words, where an `@` may be the person's own, as in "wraps @ 390px". Backspace takes the offer first
  and leaves the `@`. Every other way of posting accepts it too: the post button, ⌘Return, the ✓, Esc, and
  whatever closes the popover or edits another comment, since the `@` is highlighted. For those last the
  core holds the words with the name accepted (`EditorCore.Composer.offered`). The caret moving, the field
  losing the focus and an input method composing drop it. Deleting, undo and loading a comment to edit offer nothing.
  A second after an `@` is typed, the log says what became of the name, without the person's words:
  `[comments] typed @ agent=<client> offered=<bool> composing=<bool> shows=<bool> opacity=<n> went=<method> key=<bool>`.
- The offered name is laid out in the field editor's text after the caret, so the field wraps and
  grows as it will once the name is accepted, but it is not one of the comment's words. Read the
  words from `ComposerField.words`, never `stringValue`, which holds the offer while the field is
  edited. The offer goes before any change reaches the text, so neither undo nor the core's draft
  ever holds it, and accepting it is one undo step. It fades in over `ui.pinPopoverDuration`, which
  the motion setting scales. VoiceOver reads only the words, and hears the name as it is first offered.
- Every change inside the popover moves, on springs that settle in `ui.pinPopoverDuration`, which
  the motion setting scales (`PinPopoverColumn`). Each row sits in a slot whose height springs, and
  the rows are laid out from those heights, so they never overlap. A row that comes, a comment, the
  working row or the "Resolved by …" line, opens its slot and fades in as it is uncovered. A row that
  goes folds its slot away as it fades out. The rows after them follow, and the popover's height is
  its slots', so it grows and shrinks round its arrow. Where the popover is shorter than its rows, they scroll
  behind the field, which stays at the bottom (`PinPopoverColumn`). The newest comment is in view as it opens and as
  one comes, until the person scrolls up. The comment the keyboard is on, whose keys delete and edit it, stays in view
  whatever changes, clear of the fade at the top. The field growing or losing a line eases out
  instead, over `ui.pinFieldGrowDuration`, which the motion setting scales, so it starts at once,
  covers most of the line early and stops without a spring's slow settle, and the popover's height
  follows it. `ui.pinFieldGrowEase` is the power of the ease-out, `1 - (1 - t)^power`: 1 is linear
  (`PinPopoverColumn.Growth`). It never passes its target, so nothing bounces. On whole points the
  ease-out's tail is under half a point, so at the default power a 16 pt line lands its last point at
  about 0.6 of the duration. It moves on whole points, since AppKit puts a window on whole
  points: on half points, the popover's edge and the capsule's would part by half a point at every other step. Words that change in place, a delivery's
  status or note, a comment's colour on Resolve and Reopen, the "Resolved by …" words and the
  placeholder, fade out over what replaces them (`PopoverFade`), and so does the ✓'s symbol. A row stays the same view while it shows the same thing, a comment's row while its
  comment is there (`PinPopover.showComments`), so a change moves only what changed. A row fading out
  takes no presses, from the pointer or the keyboard, and is gone from VoiceOver. When the keyboard
  focus was on it or on its ✓ or trash, the field takes the focus (`PinPopover.update`).
- The pin's first comment shown ends its top line with a ✓ before its trash (`ResolveAction`).
  On an open pin it shows with the trash, while the pointer or the keyboard focus is on that
  comment or on them. It resolves the
  pin, posting the field's words first while it holds some, and its tooltip says so. On a resolved
  pin it is filled and always shown, and it reopens the pin. A new pin has none. The ✓ and the
  trash fade in and out, stay in the accessibility tree while clear, and are the comment's
  VoiceOver actions too. With Full Keyboard Access, Tab reaches them after their comment. A popover
  that opens under the pointer shows the buttons of the comment it is on, and a comment that came
  or moved under a pointer that stood still shows them once the rows come to rest.
- Each comment in the popover has its own Delete, for the person's and an agent's alike: a trash
  button ending its top line, shown while the pointer or the keyboard focus is on the comment, Delete Comment in its
  contextual menu, the Delete key on the comment when Full Keyboard Access focuses it, and a
  VoiceOver action (`CommentRow`). It sends `ComposerInput.delete`, which empties the comment as an
  edit would, so it is one "Delete" undo step and the pin goes with its only comment.
- When the editor lands on a screenshot with numbered pins, the lowest-numbered open pin's popover
  opens (`ComposerInput.openFirst`, from `AnnotationController.landed`), unless a popover, a drag or
  typing is under way, or every pin is resolved. It does not select the pin, and it opens without the keys
  (`Composer.takesKeys` false; the panel is ordered in without becoming key). So
  the tool letters, Delete and the arrows act on the drawing as they would with no popover. The
  field takes the keys when the person clicks into it, and when they act on the popover in a way that
  makes the core's `Composer.takesKeys` true: a click on a comment to edit it, a Delete, a Resolve or
  Reopen, or the pin opened again with a click, Return or a list (`PinPopover.update`). Esc closes an open popover before it closes
  the editor.
- In the editor, the pointer resting on a pin with a number for `ui.pinHoverWait` opens its card
  (`PinHoverCard`), while no popover, menu or drag is under way, so a pointer that only crosses a pin
  opens none. The wait is a dwell time, which the motion setting leaves alone. A pointer back on a pin
  whose card is closing turns that card round at once. The card opens over the teardrop as a popover
  does. It is laid out and drawn once at its whole size, then grows from `ui.pinHoverFrom` of that size
  about the teardrop's tip as it fades in, and closes the same way back. The opacity moves evenly over
  `pinHoverDuration`, while the size follows a spring that covers half its travel in the first quarter of
  that time, so the card turns opaque as it grows rather than before. A step changes only the card
  layer's transform and its views' opacity, so it draws no gel. The card is in the popover's glass with
  the teardrop's gel rim (`PinGelRim`). Its corner at the tip is square unless the card turned away from
  an edge, and its other corners take the rim's radius. The panel draws the pin's teardrop under the
  card, its gel body (`PinGelBody`) and number as the editor draws them, and the editor leaves its own
  teardrop out meanwhile (`EditorPins.Shown.covered`). The card takes the teardrop once its panel has
  drawn it, and hands it back when it has closed, staying on screen for `PinHoverCard.handOver`. The
  two windows can reach the screen a frame apart, so either way both draw the teardrop for that frame,
  rather than neither. The glass lets what is under it show through, so the panel's teardrop fades out
  over the second half of the card's fade, once the card is there to take its place. The glass is cut by
  its layer's rounded corners (`PinHoverCard.cut`). It is laid out as a popover comment: the first writer's
  avatar, name and how long ago, muted, then under the name the first comment's first line and
  replies. Its labels are placed by their alignment rects, as the popover's constraints place its own, so
  their words line up. The replies are `ui.pinHoverRowGap` under the first line, and the card ends its inset
  under its last baseline, or under the avatar when that is lower. A selected pin's ring is left off while its card covers the teardrop, leaving included,
  since the ring goes round that teardrop. A press on the card is a press on its pin's teardrop, which the card
  covers: a click opens the popover with any tool and a drag moves the pin. The card's panel takes
  the presses on the pixels it draws and hands them to the editor through `EditorView.take`
  (`PinCardRoom`, `EditorView.relay`), and a press on the card's shadow lands where it is. The second
  press of a double-click on the card is dropped, so it does not land on what was under the card.
  A press, an open popover or a parked editor takes the card away at once; during a press the panel
  stays, clear, until the release. The card stays while the pointer is on the pin or on the card,
  and goes back into its teardrop when it leaves both. Its panel takes the moves over the card from
  the editor's window, and the pointer can leave the card without the editor hearing a move. So
  while the card is on screen it also hears the moves the editor's window does not, over the card,
  Vignette's other windows and other apps (`PinHoverCard.watchPointer`), and the core hears from it
  where the pointer went (`EditorView.pointerMovedWhileCarded`). A pin that was clicked grows no card again
  until the pointer has left it (`EditorPinUI.pressedPin`), so closing its popover does not bring the
  card straight back. VoiceOver reads the pin instead of the card. The card's width is `ui.pinHoverWidth`
  and it opens over `ui.pinHoverDuration`, which the motion setting scales. Its name is in
  `ui.pinHoverNameTextStyle` at `ui.pinNameWeight`, its first line in the words' style and its time and replies in the
  small text's, and its shadow is `ui.pinHoverShadowOpacity`, `ui.pinHoverShadowRadius` and
  `ui.pinHoverShadowOffset`, read each time it shows. The card draws in a
  borderless panel of its own, a child of the editor's window at the
  toolbar's level, above the stack's column. So it reaches past the picture's frame over whatever is
  beside the editor, as the popover does. AppKit puts a window on whole points, so the panel's frame is
  rounded out to them and the card is laid out from it. Its teardrop then lands on the pixels the
  editor's teardrop is on, and does not jump when one hands it to the other. It grows the way the teardrop faces and turns back on an axis
  only where the screen's visible frame, or the part of it beside the stack (`pin-popover-place.md`), has no room that way. The glass blurs what is behind the panel.
