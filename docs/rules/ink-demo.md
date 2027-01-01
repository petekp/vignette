# Live ink's demo

Live ink's demo plays at the top of the Live Ink tab in Settings and at the top of setup's live ink
page. Both places show the same view, `InkDemoMasthead`. It is a small Mac's screen with a soft light
round it, showing a menu bar and a browser window. The page in the window is a drawing on a night
sky, drawn the way the first Macintosh drew: one bit a pixel, in large square cells. It opens on a
rough sketch of a whale, a few stars joined by straight lines, and three comments make it a drawing
(Pete, 12-25: "3 Sketch to drawing").

1. The pointer holds the chord, drags an area round the sketch and types "draw this out of stars".
   Stars sweep over the sketch from snout to tail, and its lines go where they pass.
2. It clicks the whale's small tail and types "make this tail bigger". The tail grows a little past
   full flukes and settles.
3. It clicks the empty sky under the whale and types "add waves down here". Three rows of waves
   roll out from the pin to both sides along the bottom of the page, across its full width. The
   card covers their right end while it is up.

Each sent comment leaves the window as a card, as a real one does (`docs/live-ink-sent-pins.md`). The
card slides into the screen's bottom right corner, the pin flies to its top left corner, and the
thinking light moves round the pin there while the drawing changes. When the change is done, the pin folds
back (Pete's pick in the Annotation Studio, Fold back) and the card slides out before the next
comment starts. The demo shows one card at a time, and no notice on it. The pointer stays where it
clicked until a moment after the pin is on the card, so it never seems to drag the pin.

The finished drawing then holds, whole and uncovered, for about 2 s after the last card has left
(`InkDemoScript.held`). Then the page dithers back to the sketch, and the loop starts again.

## The files

- `InkDemoScript.swift` is the story as data: each comment's place, words and times, the pointer's
  path and when each key is down. It is pure, and `Tests/InkDemoScriptTests.swift` plays it without a
  window. Change the timing there, not in the player.
- `InkDemoSky.swift`, `InkDemoSky+Whale.swift`, `InkDemoSky+Draw.swift`, `InkDemoWhale.swift` and
  `InkDemoGlyphs.swift` draw the page's cells for any time of the story. They are pure too, and
  `InkDemoSky.cells(at:reduceMotion:)` is the only way in.
- `InkDemoPicture.swift` shows those cells as a layer. `InkDemoField.swift` is the comment field.
  `InkDemoPlayer.swift` runs the clock and moves the pointer, the pin, the area and the field.
  `InkDemoKeys.swift` is the keys.
- `InkDemoDesktop.swift` draws the menu bar and the browser window at the desktop's size, 1200 by
  776 points, and the masthead scales it down to the screen, 376 points wide. It follows the window's
  appearance while it plays. In dark mode its menu bar is black at 32% over the wallpaper, and its
  title bar is grey 0.17, with an address pill of white at 8%, a window edge of white at 20% and
  light words, as a Mac in dark mode draws them. The black sky is the same in both modes (Pete,
  12-25). Its menu bar's words are white, as macOS writes them over a dark wallpaper.
- `InkDemoLook.swift` holds the wallpaper and the corners. The wallpaper is a small four-point star
  and a dot tiled as a desktop pattern (Pete's pick, 12-27), one bit a cell in two colours at the
  page's cell size, drawn once into an image (`InkDemoWallpaper.image`). It is the same in light and
  dark mode. The light round the screen is the wallpaper, blurred, so its colours are the
  wallpaper's own (`InkDemoGlow`).

## The corners

- The card is Vignette's card at half size (`InkDemoPlayer.pinScale`), so its corner is half of
  `ui.cardCornerRadius`.
- The screen's corner is the card's corner plus the card's margin, so the card in its corner is
  concentric with the screen (`InkDemoCorners.screen`).
- The browser window's corner is macOS 26's window corner, 26 points, at the desktop's size.
- Every corner is continuous, the card's shadow path and the address field included. What follows a
  shape at a small distance takes that shape's corner: the light round the screen and the dimming
  take the screen's, and the window's edge line is drawn inside the window.

## The hand

The pointer and the keys move as a hand does. All of it is a pure, seeded function of the story's
time (`InkDemoScript.Reach`, `drag`, `keystrokes`, `chordKeys`), so every loop is the same.

- A reach takes as long as Fitts's law gives for its distance and target width. It is two
  minimum-jerk moves: one that covers most of the way along a slight bow, starts quickly and ends
  a little short or, sometimes, a little past, and a short one onto the spot. Each comment's seed
  gives each reach its own bow and miss.
- The pointer rests before it presses (`restBeforePress`) and stays still while it types.
- A drag presses, waits a beat (`pressBeat`), moves with a changing speed, and lets go a beat after
  it stops (`releaseBeat`). It ends exactly on the area's corner.
- The two keys go down one after the other and come up in turn, never in the same frame.
- Typing follows the rhythm of Dhakal et al., "Observations on Typing from 136 Million
  Keystrokes", CHI 2018: faster inside common words and across hands, slower round spaces and on
  repeated letters, with a pause before some words and before Return. It makes no typos.
- None of this changes what Vignette draws: the field, the pin, the card and the light are live
  ink's.

## The picture

- The page is a grid of 239 by 138 cells, one bit each. It changes 12 times a second, on whole twelfths
  of a second (`InkDemoScript.pictureRate`). The pointer, the pin, the area and the field move at the
  display's full rate.
- Each step is drawn on a queue of its own, two steps ahead (`InkDemoPicture`). The main thread only
  swaps a ready image into the layer. A step whose image matches the one shown keeps that image, so
  Core Animation does no work for it.
- The image holds a pixel for each cell, and the layer scales it with nearest-neighbour filtering. At
  2x every cell is exactly 3 device pixels. At 1x the picture keeps the same size, so a cell is 1.5
  pixels and nearest-neighbour makes cells alternately 1 and 2 pixels wide. That is the chosen
  trade: the picture never blurs and is the same size on every display.
- Nothing in the picture moves by part of a pixel, and nothing blurs. Use Metal only if a measurement
  shows the layer missing frames.
- `InkDemoSky.starColor` and `skyColor` are the picture's two colours. The black night sky with
  white stars is the chosen pair. White paper with black stars is the same two constants swapped.
- Once the whale is filled in, only its eye moves: it blinks every 4.3 seconds and looks toward the
  pointer. The waves drift sideways three cells a second, each row the other way from the one above. The
  drift counts whole picture steps, so it steps evenly: every 4 steps at the picture's 12 a second.

## Live ink's parts in the demo

- The pin and the area are live ink's own, drawn by `LiveMarksLayer` at half size:
  `InkDemoPlayer.markStyle()` halves every length in the person's mark style. The Mac on the screen
  is a miniature, so its comments are too. The pins are numbered 1, 2 and 3, as live ink numbers a
  screen's pins.
- The card is `InkDemoCard`, at the same half size: the person's card settings halved, with the
  window's picture as it was sent. Its pin is drawn by `SentPinsLayer` and flies by `SentPinsFlight`,
  as a real card's does, its light is `LivePinTide` and its fold `CommentFinish.foldBack`. Each
  is a function of the demo's time, so a film shows them as the demo plays them. The card's beats
  follow a real send in order: Return, the card slides in, the pin's thinking light fades on the
  window, the copy takes off, the light starts in it as it touches the card, it settles, the answer changes the page, the turn ends, the pin folds, the
  card leaves. Some waits are shorter than a real send's (`InkDemoScript.storing`, `reading`,
  `turnEnds` and `cardStays`), and the card does not draw the pin on its own picture yet. The card is
  over the comment field, as a card's panel is over live ink's resting overlay, which the note's
  popover hangs from. It is laid out past the screen's edge at Return, and its pins' gels are made in
  the frames before it slides in. In the page's opening the card's gels are placed, laid out
  (`PinGel.lay`), given the pictures they are drawn into (`PinGel.makeSpare`) and drawn, each in a
  frame of its own.
- The pins, their areas' outlines and the card's pin have the light of every marker, which stands
  still, and their gel's edges and shadow are as fine for their half size as a real pin's
  (`GelStage`, which `InkDemoStage` is). `InkDemoPlayer.markStyle()` halves every length of a pin's style, its area's
  outline and the outline's corners included.
- The demo shows only what live ink does.
- The screen dims round a drawn box as live ink's veil dims a display (`docs/live-ink-veil.md`), at
  both places the demo plays (Pete, 12-19 and 12-23), and only for a box (Pete, 12-26: "Only the
  box"). A click on a point gets none. `InkDemoVeil` draws it with live ink's own `LiveVeilDrawing`
  and `LiveVeilOpening`, and takes `LiveVeil`'s times: it comes in over `liveInkVeilFade` as the
  drag draws the box, follows the box while it is drawn, and lifts over `liveInkVeilLift` at the
  first letter typed or when the field is sent. It is `liveInkVeilDark` deep, since the page is the
  black night sky in both appearances.
- The player calls the veil from the pin's own state: its box and its field's words
  (`InkDemoPlayer.showVeil`). Nothing in it names a comment of the story, so a new story keeps it.
- The veil is drawn in live ink's points and scaled to half, like the pins, so its opening keeps
  its size beside them. It sits over the page and under the pins, the field and the pointer. It
  covers the screen below the menu bar and stays inside the screen's rounded corners. The
  menu bar stays clear, since live ink's veil is under the real one.
- The gesture is today's: the chord held, then a click or a drag, and the field opens at once with
  the keys still held. The demo's pointer is the Comment cursor while its keys are down, as the real one is
  (`docs/live-ink-inking.md`), and an arrow the rest of the time. Both are drawn at the size macOS draws them.
  The real one waits `ui.liveInkFieldDelay` or for the press. The demo's changes as the first key goes down, a
  fifth of a second before its press. The area grows under a `LivePinPress`, and the pin is placed where the press
  places it. A pin with no area blooms out of its tip (`pinBloomDuration`), and its field waits until
  the pin is half grown, so the field never shows beside nothing.
- The keys sit centred under the screen, 4 points below it (`InkDemoPlayer.keysGap`), in the room
  the screen's light spreads into, in their own view (`InkDemoKeysView`) outside the screen's
  rounded clip. They sit on a plate of the page's dark colour, since `KeyboardKey` draws them in its
  dark appearance. The plate ends 5 points above the masthead's bottom edge, so text placed under the
  masthead, as on setup's live ink page, starts below the keys.
- Nothing in the first comment builds or draws for the first time in the frame it appears. The gel's
  pipelines are built on a background queue as the demo starts (`InkGel.buildAhead`). In the
  page's opening, from 0.5 s, `InkDemoPlayer.prepareNext` does one piece a frame: the field's colours and
  each of its words (`InkDemoField.prepareNext`), and the page's brightness. The pins choose their edge
  from that page, as a pin on a page does (`LiveMarksLayer.page`), never from the screen: the screen's
  read leaves out Vignette's own windows, so it would give what lies behind Settings. Then it reads the pin number's face (`PinTeardrop.readFace`) off the main
  thread. Never draw a pin early in a hidden layer: in the VM that frame took 12.7 ms, and the
  next commit waited 68 ms on the window server. In an optimized test build on the M4 Max, the pin's
  letters take 0.4 ms after the face is read and 2.7 to 3.1 ms before.
- The gels' Metal work never idles for more than 0.5 s while the demo plays. Once there has been no
  gel commit for longer than a point between 1.0 and 1.7 s, the next one waits 4 to 6 ms on the main thread to be scheduled (`GelDrawable.show`). The
  second and third comments' first frames come after such a pause, and the first comment's does from the
  second loop on. So from the preparation on, the player commits a one-pixel clear on the gels' queue every
  0.5 s (`InkGelWarmth`, which live ink's chord keeps too). It runs only in the clock's frames, so it stops whenever the demo
  does. The measurements could not tell the gels' queue from the app's Metal work as a whole. In an
  optimized test build on the M5, against the main before it, the clears took the comments' first commits
  after a pause from 14 of 15 waiting over 3 ms to none, with a median of 0.43 ms. They took the first
  comment's preparation step from 12.4 to 17.7 ms to 4.4 to 8.0 ms. The frame of the first clear, at 0.5 s,
  went from 0.9 to 1.3 ms to 2.9 to 6.7 ms.
- Everything that moves while the demo plays is a layer, the keys included: nothing SwiftUI
  watches changes until it stops. Setup's window can be dragged by its background, so each layout
  of its hosting view makes AppKit work out the window's drag region again. The next commit then
  waits for the window server. With the keys drawn by SwiftUI, setup had 27 to 31 main-thread turns
  over 8.3 ms a loop, and 4 to 6 with them as layers. `InkDemoKeys` draws `KeyboardKey` as the
  dark appearance shows it. Its glow is two shadows, from the edge and from the face, fitted to a
  recording of the SwiftUI keys with `CARenderer`. The edge and the glow come and go by their
  layers' opacity, so the bouncing spring cannot take them below zero.
- The field is drawn for the demo (`InkDemoField`). Its outline, its motion and the soft edge its words come in behind are live
  ink's own (`PopoverOutline`, `PopoverMotion.shares`, `PopoverEdgeFade`), at the demo's size. The demo's field is 150 points wide, half `NoteLayout.width`, with words of
  10.5 points. It has one row, the words with Return beside them, and no target, since the comments
  go nowhere. It takes its placeholder (`NoteContent.sendPlaceholder`) and its colours (`NoteLayout`, `MessageTextField.placeholderColor`) from live ink.
  It closes at Return, as a comment sent to a session does. Change those in live ink,
  and the demo follows.
- The field hangs from its pin as live ink's field does (`LiveAnswerLayout.fieldHang`): beside the
  teardrop, right of it first, then left, above and below, on the first side where it stays on the
  page and off the pin's own area (`InkDemoPlayer.fieldPlace`). On that side it is centred on the
  teardrop and slid along the side onto the page, and its arrow points back at the pin. A test
  checks that each field stays inside the page, off its pin and off the whale, its sketch and its
  grown tail. The field is wide for the page, so the whale sits in the page's left half and the
  fields hang in the sky to its right. Move a pin in `InkDemoScript` if its field needs room: the
  first comment's area is drawn from its bottom right corner, so its pin is at the top left and its
  field fits above the sketch, and the tail's and the waves' pins sit far enough left that their
  fields fit right of them. The pointer waits high on the page's right, clear of the fields and the
  waves.

## What the demo may not do

- It is only a picture to the real pointer. It takes no clicks, keys or focus, and the pointer keeps
  its own cursor over it: the masthead does no hit testing, and the demo's pointer is a layer.
- The light round the screen has room inside the masthead's frame (`InkDemoMasthead.glowRoom`), and
  nothing clips the frame, so no edge cuts the light off.
- Nothing runs while the demo cannot be seen. The clock (`SetupInkStage`, on `InkClock`) stops when
  the view leaves the window, when the window is covered or minimised (its occlusion state),
  when the demo is scrolled out of the tab (`InkDemoStage.isScrolledAway`), and
  when `ui.motion` is 0 with Reduce Motion off. It starts again as soon as all of these hold: the
  view has appeared, its stage is in a window (`SetupInkStage.movedToWindow`), it is within
  32 points of what the scroll view shows, and the window is visible. SwiftUI can report the view as appeared before its stage joins the window, so the
  stage's move into the window is one of the moments the player checks. The picture's queue draws only for a step the clock
  asks for, so it stops too. A stopped demo shows a still of the finished drawing.
- With Reduce Motion, the page shows a still of each comment's result and changes to the next by a
  dither. The whale does not blink and the waves do not drift. The pointer waits at each comment's place
  instead of travelling, and an area is whole from the click.
- The pointer stays visible while the demo plays, and moves on the display's pixels.
- The masthead's accessibility value says what the loop shows. Change it when the story changes.
