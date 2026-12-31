# The stack

- The stack runs to the bottom of the screen and steps around the Dock (`StackLayout.area`,
  `StackAreaReader`). The column sits above the Dock, and the mask and the hair of alpha that catches
  clicks are lifted with it, so a click on a Dock icon under the column still reaches the Dock.
  `annotatorRoom` and `annotationFrame` keep reading `visibleFrame`: the annotator must not go
  under the Dock.
- A presentation keeps to one screen, and `ThumbnailController` pins that screen's display number
  (`pinnedDisplay`), never its `NSScreen`. AppKit makes new `NSScreen` objects when the screens
  change, a Dock that moves or hides included, and an old object keeps the visible frame it had.
  `screen` looks up the current object for the pinned display each time, so the stack, the dim and
  the annotator's re-fit read the visible frame as it is now. `AnnotationController` does the same
  with `zoomDisplay`. `scripts/check-screen-stores.py` fails any other stored `NSScreen` outside
  its `ALLOWED` list.
- A card in the stack and the same card in flight have to cast the same shadow.
  The flight's shadow is cast by the clipped image, before the ring.
- Lone thumbnails lie under the annotator and the stack lies over it (`ThumbnailController.setPanelLevel`). With no
  picture out, thumbnails lie over notification banners, as the stack does. They go down as the annotator's window comes
  up behind the flight that covers it (`annotatorIsUp`), and back up once that window and the last flight are gone, so
  none changes sides with a picture. A press where the picture covers a thumbnail is the annotator's.
- A thumbnail that opens in the annotator gives up its slot to the next one (`moveToTop`), and comes home to the second
  (`moveBehindFront`). Left and Right in the editor keep to the order the cards came in (`StackModel.arrivals`).
- A card dragged out of the stack hands over to its drag image, and the drag image to the pour at a
  drop (`DropLanding`), with nothing changing in between. `DragSourceView.lift` draws the drag image
  with `CardView`'s views and modifiers: corners, shadow, marks and resting border, at the card's
  scale on screen and on its device pixels, in a clear margin that holds the shadow.
- The backdrop blurs with masked `NSVisualEffectView`s (`BackdropPanel`). The private CAFilter
  variableBlur ignores its mask when the backdrop renders in the window server on macOS 15, and a
  bare CABackdropLayer renders black. Do not retry. Whether a layer mask over the effect views keeps
  their blur in the window server has not been checked on screen: a `ui.backdropTopFadeHeight` above
  0 sets one, and the default, 0, does not.
- Stitching from the stack is one motion, not a file appearing later. See
  `ThumbnailController.stitched` and `TransitionLayer.converge`. With the stack closed, or
  dismissed mid-converge, the stitched card comes up as the lone thumbnail with the Copied notice,
  so a stitch never finishes in silence. A piece's number is white on a dark rounded square, so it
  is not read as a pin's teardrop. A piece's marks are not copied into the stitch's drawing as its pins are: a stroke is a fixed number of points, so a mark copied from a scaled-down piece would look thicker than it did.
  Its pins become the stitch's live pins (`docs/rules/editor-and-drawings.md`).
- The stack panel is non-activating but can become key (`ThumbnailPanel.acceptsKeys`). Never
  call `NSApp.activate` for it; the user's app must stay frontmost. A `.help` tooltip never
  shows in the stack: AppKit shows a window's tooltips only while its app is active, unless the
  window sets `allowsToolTipsWhenApplicationIsInactive`, which the panel does not. Text the user
  must see there is drawn, like a greyed strip row's reason (`UnavailableReason`).
- The app the focus goes back to is the app that was in front when Vignette took the keys, so
  closing Vignette leaves the screen as Vignette found it. `FocusReturn` follows every activation
  of a regular app other than Vignette and System Settings. It does not judge how that app came
  forward, by the person's hand or on its own: macOS does not say, and a wrong guess sends the
  person to an app they had left. The hand-back is one of two times Vignette brings
  another app forward on its own. The other is `letIn`: the person pressed a window of an app that Vignette took the
  keys back from before it heard the press. The rest open what the person asked for.
  `scripts/check-app-activation.py` holds that.
  A press on another app's window that closes the annotator or the stack leaves the person in that app: macOS
  brings it forward by itself, often only as the button is released, and `restore` waits until `comesWithin` after
  it first sees the button up, looking every `looksEvery`. When no app has come by then, as after a press on a panel that never activates its app, the focus
  goes back as after any other close. `OutsideClick.leadsAway` says
  which presses count: a left press without Command on a window at the normal level, so not the desktop, the Dock, the
  menu bar or a system panel. The level comes from the private `CGSGetWindowLevel`, because reading the window list at
  the press held the main thread for up to 18 ms. Where the call is missing or fails, the focus goes back at once.
- Which card a key acts on is one variable, `model.focused`. A shortcut runs on the selection, else
  on the focused card (`targetCards`).
- The strip's labels are out for as long as a selection exists, whichever hand built it: a selection
  is the moment the rows' names and shortcuts are wanted, and a strip that folded back to icons when
  the pointer moved onto a card read as the strip losing interest. The strip stands aside while the annotator has
  an image, since it hangs inside the room the frame may grow into: the two places that ask for its
  placement refuse (`ThumbnailController.stripFrame` and `StackView.stripPlacement`), never
  `showsStrip`, which sizes the panel, because the panel's window is not resized while a card is in
  the annotator.
- A sent note's pins hang over their card's corner (`docs/live-ink-sent-pins.md`), so the panel has
  `StackLayout.pinRoom` more room at its top and left. While a card has pins, the column's top fades only as far as
  older cards run past it (`StackView.topFade`). A press on a pin goes to what is under it, the card or another app
  (`SentPinsLayer.root`).
- A deleted card's picture peels off while a gap holds its place, so the drawn column is
  `StackModel.slots`, not `StackModel.cards`. `docs/rules/peel.md` has its rules.
- The column reaching back past its first `recentCount` to older screenshots, and building only
  the cards near the view, have their own rules in `docs/rules/stack-column.md`. Read it before
  changing `CardColumn.swift`, `OlderShots.swift`, `CardPictures.swift`,
  `ScreenshotWatcher+Older.swift`, `StackLayout+Slots.swift` or `ThumbnailController+Older.swift`.
- A card joining the open stack is not animated as a layout change. `ThumbnailController.shiftUp`
  changes the column inside `layoutPanel`'s closure, not under a transaction of its own first. With two,
  SwiftUI moved the hover to the new card inside the second, where animations are off, so the card that had the
  pointer lost its dim, ring and buttons in one frame.
- A shown card is a card an agent pointed the person at with `vignette://show`
  (`ThumbnailController+Show.swift`, `Shown.swift`). A `show` waits while the person's hand is in the corner (`handInCorner`): a press, a
  drag, a drag-select, a swipe, a converging stitch or a slide-out. A card that moves under the hand
  makes the person miss what they reached for.
- The thumbnails rest on the Shift keys (`StackSqueeze`). While any are on screen, as the stack, beside the annotator
  or alone in the corner, a press of either Shift pushes the lowest one down and the push climbs the column, whichever
  window or app has the keys. The gaps stay smaller while a key is down. The rules it keeps:
  - Each card has its own place and speed (`StackPush`), on a spring tied to the cards above and below it. A press adds
    speed to the lowest card, and never sets a place or restarts a motion. The push is added to the slide in or out, the
    scroll, a layout change and an earlier press, so none of them stops it or waits for it.
  - What lands on a card adds speed to the same springs (`ThumbnailController.landed(on:_:)`), and to two more that let it go aside and turn
    (`StackPush.Knock`). It adds to a press or a landing under way, and with Reduce Motion on it adds nothing. A comment's pins do this
    (`docs/live-ink-sent-pins.md`).
  - One display link steps every spring, on the stack's screen, from the press until they rest, and none runs at rest.
    It calls on a thread of its own (`Refreshes`), since macOS's part of each call can wait longer than a frame for the window server.
    `StackPush` reads no clock, so a test steps it.
  - Each card's view watches its own `CardPress` and moves by an offset, a scale and a lean. A press must not run
    `CardColumn`'s body.
  - The cards are numbered from the lowest one in view that is not in the annotator, and again as the column scrolls and gains or loses cards, so a
    card scrolled into view is never dropped out of it. While a key is down each card is one even step further down than
    the card below it.
  - Only the cards near the view have a spring. A card the view comes near while the key is down is down before it
    shows. A card that is moving keeps its spring while it has a slot.
  - A peel sheet over a card's slot moves with the card (`PeelStage.push`) until its gap closes, and so does the picture that leaves the
    annotator with the closing column (`Flight.push`). A sheet carries no shade, so its card darkens once it has
    landed (`StackSqueeze.coming`). Any other flight lands on the card's place at rest, and the card goes down from there.
  - A card near the pointer moves less, since it may be about to be clicked, and the cards above it stay up with it.
  - A capital pushes less than Shift alone, and less in a run of typing. In any app macOS tells how many keys were pressed,
    and not which (`KeyQuiet`), so this needs no permission. While the stack has the keys they are commands, and do not count.
  - The presses come from `KeyMonitors.flagsChanged`, from the first thumbnail on screen until the last has slid out
    (`StackSqueeze.isListening`). Cards that slide out, or step aside for a question, answer a press as they do at
    rest, on top of the slide, and a key held as they start to leave stays down. The push ends once the last of them is past
    the screen's edge (`outOfSightAt`), so no step runs in the frame that takes the panel away. The hover does not come back to them.
    A capital typed in the message field or in another app counts. Before macOS 27.3, another app's presses need
    Accessibility. The press is taken a turn after its event, since the double tap hears the same one: the stack it
    opens is not pressed by it, and the stack it closes is, as it slides out.
  - Command with Shift is a shortcut, and Command-Shift-3 takes a picture of the screen. So the cards stay still for it,
    and come up when Command joins, unless the stack has the keys.
  - The modifiers' state is read at each step, and no key up is awaited: nothing may tell of it, as when a password field
    has the keys. `ModifierChord` reads the same state.
  - A card in the annotator takes no push. As it lands with the key still down it is drawn at rest first, and then goes
    down on its spring, since a card built already pressed would darken in one frame.
  - The hover ignores the cards that move under a still pointer, or one would hand the focus to another card. A pointer
    that moves takes the hover of the card drawn under it.
  - `drawnFrame(of:)` counts the press in, so a flight or a peel starts where the card is drawn.
  - Under Reduce Motion the cards only darken. With `ui.motion` at 0 they do nothing.
- A Return pressed in the stack has its repeats taken from every window until its next event (`ReturnRepeats`). The editor
  would take one as Done and close the card the press opened.
