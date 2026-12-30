# Flights and presses

- A flight does not run down a straight line. `FlightCurve` bows it to one side and swells the card,
  both peaking in the middle and nothing at the ends, so the card still leaves and lands exactly
  where the layout puts it, `4t(1 - t)`. The amounts are `ui.flightArc` (a fraction of the path's length),
  `ui.flightArcMax` (the bow's cap in points), and `ui.flightDepth`; the motion scale multiplies the
  first and the third, so `motion: 0` and Reduce Motion give a straight line. The side of the bow
  belongs to the line rather than the direction of travel, so a flight that turns around mid-air
  keeps bowing the same way. A flight re-aimed in mid-air crosses from one bow to the other instead of
  stepping sideways. `Bow` adds up the bow of every path the flight has been on, each by its share
  (`BowShares`). The shares move on springs, so a flight aimed a third time while it still bends goes on from there.
  A flight also carries a `Look` (corner, shadow opacity, radius, y, the ring's inset, how dark it is and how far it leans, and whether
  the picture fills the frame as a card's does or spans its width as the editor's does) animated
  from `.annotator(ui)` to `.card(ui)`; `AnnotationController` reads the annotator window's frame
  shadow from the same `Look.annotator`, so the two ends cannot drift apart. The fitted frame is
  the image's shape (`StackLayout.annotationFrame`): its width is on whole points, and its height is
  rounded up to a pixel, so it holds the picture's last row. The editor spans its width with the
  picture pinned to the top, so the picture the flight centres there is less than a pixel shorter
  than the frame, and moves under half a pixel as the editor takes over. `dropShadow(id:)` zeroes a flight's shadow
  in the same run-loop turn the card appears or the annotator turns its own shadow on, so the
  shadow is never drawn twice and never missing for a frame.
- Nothing takes a flight's place until it has arrived; the annotator hides behind it before then. A
  spring's tail runs well past its nominal duration, so anything put at the exact target on a timer
  steps by what the spring still had to go. Every flight moves by `ui.flightTiming`
  (`FlightTiming.Choice`), which is `quickSpring` or `spring`, but an image that leaves with a
  dismissed column. That one moves on `FlightTiming.slideOut`, the column's own slide-out spring
  with no bounce, over `ui.slideOutDuration` (`fly`'s `spring`), and a press of Shift pushes it with the column (`fly`'s `push`). No setting picks `slideOut`, and a
  settings.json naming any other value gets the default. Each timing is
  a SwiftUI spring, so a flight re-aimed in mid-air keeps its velocity. The
  default, `quickSpring`, has a bounce of 0.07 over 0.65 of `ui.expandDuration`, tuned to first
  reach its target when `spring` does (0.27 s at the default 0.35 s). It passes the target by 0.04%
  of the path, under half a point across a laptop's screen. `spring` has `Anim.flightBounce` over
  the whole duration and passes by 0.6%, about 7 points that shrink back over its last 0.2 s.
  `slideOut` never passes its target, so it covers it only once it is within half a point. `fly`
  answers on `arrived` once the flight is within half a point of the target (`Anim.settle`), and no sooner than 50 ms, three
  refreshes at 60 Hz, after it covers the target, with the flight put exactly on it in that turn:
  the card retakes its slot, and the annotator takes the shadow back
  (`AnnotationController.landed`). The flight into the editor lifts at the last of three moments,
  which reach `AnnotationRun` as events for the opening and come back as `liftFlight`: `arrived`,
  which `lift(id:)` waits for itself; the editor's `loaded`; and its window taking presses
  (`takesPresses`). The wait for `loaded` matters at motion 0, where the
  flight can arrive before the image, and lifting it then would show an empty editor:
  in a measurement on 2026-09-23 the flight arrived 34 ms before the image did. The wait for presses keeps the flight over the
  window until the window takes presses itself, so a press there never falls through to the app
  behind. `fly` answers a second time, earlier, when the flight covers its target: at
  `Anim.passesTarget`, or once it is within half a point of it if that comes first, as it does for
  the spring with no bounce and for most flights on the quick spring (0.26 s on a 1,210 pt path). The landing comes at least three refreshes later, which the flight
  home needs to put the stack's panel on screen first. From the
  moment a bouncing spring first reaches its target the flight's rect contains the target on every
  side. A flight that covers within half a point is still up to half a point short then, which
  uncovers only the same picture underneath. So the
  annotator's window comes up there, with its own shadow off (`AnnotationController.show`), hidden
  behind the flight image until `arrived`. That is what makes the editor take the pointer the moment
  the card looks still: the toolbar and the outside-click monitor start with the window, and a
  shadow is the one thing that would show, because it falls outside the frame it is cast from. The
  keys come earlier: `prepare` orders the window in at alpha 0 and makes it key, so a tool key or
  Esc pressed during the flight already reaches the editor. Presses come later: the window server
  passes every press through a window at alpha 0, and starts giving the window its presses 6 to
  39 ms after `show` sets alpha 1, or up to 97 ms under load. Nothing announces that moment, so
  `AnnotationController.probeEvents` asks the window server every millisecond from `show` whether a
  press at the frame's centre reaches the window, looking through this app's windows above it. It
  gives up after 0.5 s. `[annotate] takes events after=<n>ms reached=true|false` reports the answer,
  and `reached=false` means it gave up. Until then the flight takes the presses (the next rule).
  Done or Esc is accepted between the two moments, so the `arrived` callback is guarded on the key,
  not the phase. A flight can also go without arriving, and a third callback, `dropped`, runs then,
  so the window never keeps a shadow that is switched off. The window is at the fitted frame by then
  whatever the zoom was: `hide` springs the level back to 1 first and comes down once that has
  arrived (`AnnotationController.fitBeforeHide`). A flight's pins change size with it, from the
  card's to the editor's, on the flight's own frames (`MarkLayers.PinGrowth`),
  so they meet the editor's at the hand-over and need no animation of their own. On the same frames one picture of
  them fades into another (`MarkLayers+Glass.swift`): below, the editor's own (`EditorPins`), with its glass, its rings, outlines
  and handles, and the selected pins in front; above, the card's flat pins in the card's order and clusters, as one layer.
  Where the pins change size against the picture, as with one fitted to the editor, each marker's glass is drawn once at the
  editor's size, in a piece of its own, and only scaled about its tip at each step (`EditorPins.scalesMarkers`,
  `PinGelPieces+Markers.swift`): drawing it again at each step took longer than a frame with 70 markers. Outlines and handles keep the
  editor's width meanwhile. At the editor's size the pieces must look just as the editor draws them, so each marker's glass bends those
  before it, though it does not draw them.
  Flat pins that the editor shows joined move into the joined marker's outline while they still hide it, and their numbers and outlines go
  before its label shows (`MarkLayers+Joining.swift`). In their own places its edge would show through them as a hard line, with two sets of numbers.
  Then the flat pins fade out quickly (`MarkLayers.flatOpacity`), so the label is soon clear. On the way
  back the glass is all but gone before they part (`MarkLayers.glassOpacity`), or the joined marker's edge would stay bare beside them.
  The fade is tied to the flight's progress, so a flight that turns round fades back. Laying the glass out takes longer than a
  frame, so a flight from a card does it hidden, before it moves (`MarkLayers.showGlass`). Its pins take the outlines the card
  or the editor worked out while it rested (`PinPaths`), and the first card that shows a pin has the glass's pipelines built in the
  background: after an update macOS compiles them again, which takes about 0.1 s. The glass goes on from the edges and
  heights the pins last had on screen (`EditorPins.goOn`). A flight can start before its picture is decoded. Its glass then has the
  light edge, and fades to the edge the picture gives it. The editor goes on with that fade when the flight lands
  (`EditorPins.takeEdges`). A parked editor keeps its pins' outlines, their places in front, their size on screen and a new box's comment offer
  (`EditorPinUI.atPark`), since parking closes the open pin and the core then no longer hears the zoom.
  A flight turned round into an editor with nothing selected fades out the glass it had over its new one (`MarkLayers.glassLeaving`).
  `MarksView` swaps one flight's marks for the next with Core Animation's actions off, and a layer of marks takes its sublayers in
  and out without one (`MarkLayers.init`). Otherwise the default transition fades the old marks out in their old places while the picture moves on.

  The picture leaving the annotator lands behind the thumbnail that is in the corner already, in the second slot
  (`ThumbnailController+Home.swift`). The first slot is taken, so the flight never comes down on a card that is moving
  out of its way. A picture that closes with no notice to show leaves the screen instead (`flyAway`), level with the
  second slot while a thumbnail has the first, and toward the first in an empty corner. The thumbnails don't move for it.
  To cross the edge level, it comes to the slot's height and size on a quick spring while a calmer one carries it across
  (`FlightTiming.leveling`, `across`). Both start together, so it never slows between them, and they bend the path, so it has no bow.
  A second picture can close before the first is gone, so `leaving` holds every one on its way off, and `present` keeps their flights.
  Its empty slot, which lies above the others, closes once the picture is gone, or as something else changes the column
  (`closeLeftSlots`). Until then `card(for:)` does not find its card.
  The slots can move while either flies, as when a capture takes the first one. `turnFlightsHome` then aims the flight
  again from where it is, so whatever moves the slots must go through `layoutPanel`.

  A flight takes two commits to start: one shows it at rest where it begins, and the next, in a turn of its own, starts
  it moving (`AfterCommit`). On the way home the toolbar leaves in the third. `DispatchQueue.main.async` would put all
  three in one commit, which took 18 ms on an M2 Mac before anything moved (2026-12-29). Work the first frame does not
  need goes in a later turn. The keys are an exception: they go back in the first, before anything moves. Letters typed
  until the other app has them are lost, and handing them over in a later turn, or from a background thread, lost more
  (macOS 27.3, 2026-12-29). With motion at 0 `AfterCommit.inTurn` does not wait for a commit. The picture still stayed on
  screen after the backdrop was gone in 14 of 40 closes filmed with Reduce Motion (macOS 27.3, 2026-12-29). The agent's
  title is drawn for the flight ahead of time, as it finishes fading in (`AgentTitleView.drawAhead`).

  The way home is the same handover the other way round. The flight starts at the editor's frame,
  the editor's frame is hidden in the commit that starts the flight moving, and its window is ordered
  out three display refreshes later (`AnnotationController.removal`, a `WindowRemoval`). The window
  server takes a window down at once, so ordered out in the turn the flight was added, the window
  left the frame empty for 4 to 9 frames before the flight showed. The flight starts from the
  editor's own decode, from Thumbnailer's cache: a lone thumbnail's flight images are dropped when
  its stack hides, and its card's picture showed for one blurred frame.
- The flight layer takes the presses on a flying card or a swallow rect, and nothing else; the matte
  rule below says why nothing else reaches it. Its content view, `PressCatcher`, takes each press
  with its drags and its release, and `FlightPress` decides where they go. Its comment and
  `FlightPressTests` have the cases. In short, a press on the card flying into the editor is held
  until the editor's window takes presses, then handed to the editor (`AnnotationController.take`,
  `EditorView.take`), and a press on any other flight is swallowed up to its release. A held event
  lands on the point of the picture that was under the pointer when it happened (`FlightSpotView`);
  after the handover, the pointer's place on screen decides. Marks drawn before the flight lifts
  appear when it lifts. A press handed over onto the text being typed goes to the text
  (`pressText`). The text view cannot track that press itself, because its tracking loop would read
  the drag and the release from the event queue, where they are the flight layer's, in that window's
  coordinates. So such a press cannot drag selected text to move it. A double-click handed over does
  not zoom before the landing (`docs/rules/zoom.md`).

  For `NSEvent.doubleClickInterval` after a click opens a card in the editor, or swaps the editor to
  one, the layer also swallows presses on that card's slot, as the hovered card drew it, before any
  flight over it (`ThumbnailController.swallowSecondClick(on:)`,
  `TransitionLayer.swallowPresses(in:for:on:)`). The `SwallowRect` is drawn with the column's hair
  of alpha, so the window server gives the layer the presses there, above the stack. Opening a card
  narrows the stack away from its slot and can slide the card above into it, so without this the
  second click of a double-click reached the app behind the narrowed stack, or opened the card that
  slid into the slot. Return and URL opens have no click and swallow nothing.

  The layer orders out once it has no flights, no swallow rects and no press down
  (`orderOutIfIdle`), because the window server sends a press's drag and release to the window that
  took the press. `watchRelease` ends a press whose release never arrives, from the button's own
  state, and logs `[flight] release missed`. The layer stays up while the editor is open, and a lone
  card's panel goes on screen under it once the flight home covers the slot. Ordered in together with a change to the layer, the panel holds that change back for a frame or
  more: the image lost its shadow in 10 of 12 recordings, and in none of 12 with the panel ordered in
  0.15 s later (2026-10-31, in the VM). When the flight covers the slot, the display has shown both turns
  of the exit, and the panel still has three refreshes to come up before the card lands. At motion 0 the
  two moments come together, and that case was not measured. A pointer over a flight gives the stack a hover
  exit, so a card landing from the editor takes its hover from where the pointer is
  (`ThumbnailController.hover(landing:)`). One limit remains: the window server applies a
  window's new pixels or alpha 6 to about 30 ms late, so a press in that interval goes to what was
  there before. One press passed through at motion 0, probably that way, 27 ms after `show`. A hand's
  second click does not meet it, since it lands on the card's slot and not where the editor appears.
- "Click outside" detection goes through `OutsideClick`. A plain global mouse monitor also
  reports clicks on this app's own floating windows, so the topmost window under the cursor is
  checked first. The stack and the annotator each own one; its token never leaves that
  file. A click outside has one owner, so nothing rests on the order in which `GlobalEvents` calls
  two watches. While the corner is the stack, only the stack's watch runs: the annotator
  starts none (`show(watchesClickOutside:)`), and the stack's dismissal takes the editor down with
  the column. The run then ends as `clickedAway` (`DismissReason.runEnding`), so the focus goes back
  as the editor closes, after a zoomed editor's fit-out, as it does for a click outside the editor
  over lone thumbnails. A press on another app's window tells `FocusReturn` first, and the person stays in that app
  (`docs/rules/stack.md`). Over lone thumbnails only the annotator's watch runs. The choice made in
  `show` holds while the annotator watches: `CornerPresentation` makes no stack from `selected` or
  `cardLanded` while the editor is open, and the shortcut closes the editor, which stops its watch,
  before it lists. The annotator's ignores clicks
  for `outsideClickSettling` after its window is ordered in: the window server does not report the
  new window under the cursor for a few milliseconds, and a press inside the frame then reads as
  outside. That is a race, not motion, so the scale does not touch it.
- A screenshot's transparent pixels are never see-through. The annotator's frame, a card
  (`CardView`) and a flight (`TransitionLayer`) paint `Config.matte`, `#1a1a1a`, behind the image,
  so nothing changes when one takes over from another. The matte is also what routes the annotator's
  clicks. Its window spans at least the screen's visible frame (more after a re-fit, `zoom.md`) and is clear outside the frame, and the window
  server gives a press to a window only where its pixel is not clear. So every press on the frame
  reaches the editor, and a click outside it reaches the app behind, where an `OutsideClick` sees
  it and closes the editor. A shadow passes presses too: asked about points from
  1 to 64 pt outside a card, the window server named the window behind every time, for a layer
  shadow like the annotator's and a SwiftUI shadow like a flight's. So the annotator's shadow and a
  flight's are click-through. All of this holds for the annotator and the flight layer only while
  `ignoresMouseEvents` is never set on either: set either way, the window takes or passes every
  press, whatever its pixels.
- Every animation springs, except those that ease on purpose: live ink's Core Animation layers and
  its popovers' fades (ADR 0027 says why for a closing popover), the fade-in of the panel that holds
  an answer's buttons (`LiveAnswerActions`), the note's target and return key moving to their row
  (`NoteContent.layOut`), the toolbar's words giving way (`ToolbarView.words`,
  `nameSwap`), a mark's draw-on (`ShapeMarkLayer.drawOn`), the pin popover's field growing or losing
  a line (`PinPopoverColumn`), the menu bar intro, the menu bar icon's crossfade when the update dot
  comes or goes (`setIcon`), and the card slide-in's eased choices for `ui.slideInCurve`
  (`Anim.swiftUI`). `scripts/check-animations.py`, run by `build.sh --test`, counts each
  `CAMediaTimingFunction(` and each eased or linear SwiftUI curve in `Sources/`, and fails a file
  whose count differs from its entry in `ALLOWED`. Each entry says why that file eases.
  `.linear(duration: 0)` is a change made at once, and is not counted. An animation that names no
  curve is not seen: a `CABasicAnimation` without a `timingFunction` is linear, and an
  `NSAnimationContext` group without one takes AppKit's default.
