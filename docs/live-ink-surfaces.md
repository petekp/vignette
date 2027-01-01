# Live ink: surfaces and the event tap

The overlays that hold the pins on each screen and Space, the marks on windows, the event tap that takes the pointer while inking, and inking over menus. The rest of live ink's rules, and which file owns which part, are in `docs/live-ink.md`.

- Live ink is an option (`liveInk`), turned on as `docs/live-ink-setup.md` says. `LiveInk` owns it: the chord, and a surface per screen per
  Space, each a `LiveInkOverlay` and the marks on it. A mark placed on a window belongs to that window
  (`LiveWindows`) and keeps its offset from the window's top-left, whatever the window's content
  does: a scroll, a page's own change or a resize leaves it where it is. It moves with the window,
  windows above it cover it, it fades out as the window minimises and back 0.2 s after the window
  lands again, and it goes when the window closes. When the
  window shrinks past a mark's point (`LiveWindows.point(of:)`), the mark fades out until the window
  grows over that point again (`LiveWindows.fits`); a reply, a popover that may hang past the edge,
  stays (ADR 0024). A mark on no window stays at its place on the screen.
  When a smaller resolution leaves it on no screen, it moves the least way back onto its screen, as
  macOS moves a window (`[live-ink] moved <n> onto the screen`).
  Live ink reads another app through Accessibility only by `WindowAccessibility.app(_:)`, which gives none
  without the whole permission. With only some apps allowed (macOS 27.3), a read could bring up macOS's
  question over the comment.
  The note's URL and the page an answer keeps to come from the app's Accessibility tree. Only an
  Electron app is asked to build its page's tree (`AXManualAccessibility`,
  `WindowAccessibility.requestTree`), and only when a mark lands where it has none, since it keeps
  the tree until it quits (`[live-ink] accessibility tree requested`). A Chromium browser such as
  Chrome or Dia is not asked, so its page gives the note no URL, unless it runs with
  `--force-renderer-accessibility`, as the demo's Chrome does.
- Marks go under the sheets, child windows and popovers that an app opens over its own window
  (`LiveWindows.giveWay`). macOS keeps such a window in one order with the window it belongs to, so an overlay
  cannot lie between the two. The overlay stays over both and leaves out what lies under the other window
  (`WindowOverlay.cut`). The cut is that window's plain rectangle, since the window list does not give its rounded
  corners. A menu is over the overlay by its level and needs no cut. A cut counts as a window over the marks, so an
  unsent pin wholly under a sheet waits as it does under any window. Vignette's own windows are left as they were:
  the overlay on one of them is its child.
- The window list is read once as a pin is placed, as the button comes up, and every step of the placing uses that list
  (`LiveInk.windowList`). It is never the list from the press: a window may have moved, closed or opened a menu since. A
  tick of `LiveWindows` reads it once too, and again after it orders an overlay, so each place there that orders one calls
  `orderChanged`. The first tick after a placing reads nothing (`hasJustPlaced`): a read then waits about 2 ms for the
  window server to order the overlay that the placing just ordered. At rest the look after it comes a tenth of a second later. A read takes about 1 ms of the 8.3 a refresh has, and more with many windows open.
  One read in an opening waited 14 ms. So `LiveWindows` starts at rest, and reads at every refresh only while something may move a
  window or its marks wait for it: the mouse button, from the press to 0.6 s after the release; a key with Command, or one that
  may close what the marks are cut out under; an app that comes forward or gets the keys back; a move, a new size or a new
  window that Accessibility tells of; a window that changes size, or has just come back on the screen; and an overlay of one of
  Vignette's own windows while it is over the veil. Raising `activeUntil` gives the link the display's rate at once.
- A hold makes one overlay ahead, 0.1 s after its cursor shows, and the next 0.7 s after a mark took that one, since making
  one takes about 3 ms (`LiveInk.readyOverlay`). Made as the button goes down, it held up the frames of the press. It
  belongs to no window until a mark lands on one. The end of the hold closes one that no mark took.
- An overlay joins no other Space, so macOS keeps it where it was put up; it is closed, never
  ordered out, since ordered in again it would come up on the active Space. A surface exists while
  it has marks or hands one to its window, and the active Space's while the chord is held, so an idle live ink puts no
  full-screen window over every app. Captures show every live ink window as the person sees it, but for
  a screenshot of one window on macOS 27 (the next rule). An
  ask's own pictures leave Vignette's windows out, since the packet draws the pins in itself
  (`LivePacket.shownInArea`). At rest it sits at level 1, above normal windows and below
  the dim (2) and Vignette's floating windows, so the stack and the annotator cover the marks, and
  so do menus, the Dock and other apps' floating windows. It passes every press then
  (`ignoresMouseEvents`). While the chord is held it is inking: it rises to `.screenSaver`, and the
  pointer's events come from an event tap (`LiveInkTap`, below).
- While inking with the tap on, the overlay passes the pointer through, so the app under it keeps what it showed
  under the pointer: a hover colour, a hover menu, a tooltip, a toolbar button's highlight. As soon as a window over an
  app takes the pointer, the window server tells the app that the pointer left. With the overlay taking it, a tooltip, a
  native toolbar button and Chrome's hover colour and menu went 64 to 108 ms after the chord went down, while Safari's
  hover colour and menu stayed. With a stand-in overlay that passed the pointer and a tap on, all of them held in 12 of 12 tries,
  moves included (macOS 27.3 in a VM, 2026-12-30). A native button the pointer had moved
  off lost its look in 11 of 20 films that took a screenshot at each step. It kept it in 30 of 30 holds without those, live ink's
  own 5 included, with the pointer off it for 11 s. The overlay takes the pointer itself, over clear pixels too, as the
  matte rule says, only while inking with no tap: when macOS refuses it, or has turned it off for the person's input.
  `tapTakesPresses` is set before inking starts and cleared after it ends, so it never takes the pointer for a moment between.
  When the chord is let go, the app hears the pointer again as it next moves.
- On macOS 27, a screenshot of one window (Space during ⌘⇧4, or ⌘⇧5's window capture) takes the app's window under the
  pins and the field, which stay up while the person picks. `screencapture` passes over a window with the property
  `passOverInWindowScreenshots` sets. This was read in the code of `screencapture` 27.2.1, and no picture was taken
  there. macOS 15.7.7 does not know the property (tried in a VM on 2026-12-25): a click on the field takes the pins
  and the field alone, without the app's window. macOS 14 and 26 are unchecked.
  Each panel and popover live ink puts up sets the property, a popover each time AppKit shows it, since AppKit may make
  a new window. The target's menu is AppKit's own window and does not have it. The call that sets it,
  `CGSSetWindowProperty`, is private and looked up as the app runs. Where it is missing or fails, the log says so.
  macOS 15 accepts the property and ignores it, so there the log says nothing.
- While inking, an active event tap takes the pointer's presses, drags, releases, moves, scrolls and trackpad gestures before
  any app hears them (`LiveInkTap`). It drops each one, and hands the left button's events and the
  moves to the inking (`LiveInk.tapped`). `startInking` starts it before anything else: until it is on, a press
  reaches the app under the pointer, since the overlay passes it. An open menu hears every press on the screen, whatever
  window is under the pointer, so a press the overlay takes closes a menu being pinned. With the
  tap, the menu stays open and highlights nothing as the pointer crosses its items. The same holds for
  anything else that closes when a press lands elsewhere, so the tap needs no list of element kinds.
  Measured 2026-10-26 in a VM, on Finder's File menu, a desktop right-click menu and Control
  Center's panel.
  While the tap is on, no app on the Mac hears a click. So it exists only while inking:
  `startInking` makes it, and `stopInking` stops it, whatever ended the inking. A process that exits
  takes its taps with it (checked with `kill -9` mid-press). The callback runs on a thread of its
  own. It hands each event to the main thread (`EventTapThread.onMain`), and at a press tells `LiveKeyTap` to keep the keys
  that follow (`docs/live-ink-typing.md`). macOS turns off a tap whose callback is slow to
  answer. With the callback on the main thread, a 4.8 s stall as inking started turned the tap off
  in the VM, and the menu under the pointer then highlighted an item. A tap turned off that way goes on
  again while inking lasts, and a press before that reaches the app under the pointer.
  So does one before the main thread hears that macOS turned the tap off for the person's input. Without Accessibility, macOS refuses the tap and the overlay takes the
  presses. Each change logs one line: `[live-ink] tap on ms=<n>`, the time since inking started,
  `tap off`, `tap turned off by macOS: …` or `error tap refused by macOS; the overlay takes the
  presses`. A press the tap misses reaches the app under it, and nothing logs it.
  The session's button state, which `NSEvent.pressedMouseButtons` reads, never counts a press the
  tap dropped. So the missed release (`watchRelease`) reads the hardware's
  state instead (`LiveInkTap.isButtonDown`).
- A window over every app's windows is one above the status bar's level that does not cover its
  screen (`LiveMenus.windowsOverApps`, `LivePacket.menuBarLevel`). Menus, context menus and Control Center's
  panel are at level 101, and so are some apps' floating panels, so the level does not tell a menu from them. The window server's own windows are left out (`LivePacket.listed`): macOS's
  recording indicator is above every menu for about 4 s after any capture, live ink's own included,
  and counting it as a menu kept the note from opening until the release. A window's marks are drawn just above that window or at level 1 (`LiveWindows.Lift`), so they would sit under
  a menu. A pin placed over a menu therefore stays on the screen's surface
  (`LiveInk.placePin`, `overMenus`), and the surface stays at the inking level until the menu has
  closed. Then each of those marks moves onto the window under it, in place (`pinOverMenus`). A mark with
  no window under it stays on the surface.
  An open menu would take the note's keys, so placing a pin closes the menus before the field opens, with
  the chord still held, and letting go closes them for a note with no pin. They close once the pin's capture has the screen, menu included, or after
  `revealLimit` (0.8 s). `LiveMenus.close` performs Accessibility's cancel action on the outermost
  `AXMenu` under each, then waits up to 0.5 s for their windows to leave. Escape is never posted:
  once the menu is gone, it would reach the frontmost app. Control Center's panel has no `AXMenu`.
  It closes on its own when the note takes the keys. When a cancel is refused, or a menu is still
  open after the wait, the note opens without the keys
  (`[live-ink] note open without the keys: a menu is still open`). The log says
  `[live-ink] menus closing count=<n> refused=<n>`, then `menus closed` or
  `menus still open after 0.5 s`, and `pinned <n> of <m> marks placed over a menu` once the marks
  have moved.
- The comment field waits only for a window over every app's that may hold a menu, or that covers one of
  the person's pins (`LiveMenus.awaited`, `LiveInk.windowsToAwait`). A tooltip or a floating panel beside the pins does not
  hold it back. A window counts as holding no menu only once its app has answered so through Accessibility.
  Those calls can block for 0.25 s each, so `LiveMenus.Look` makes them off the main thread, as the hold starts,
  at each press and as below, and only the last look counts. A window with no answer yet, or whose app did not
  answer, is waited for, so a press on the field itself waits as it does for a menu. A window
  over a pin is waited for whatever it is, because the pin's picture shows it and it may close as the field
  takes the keys. The log says `[live-ink] windows without a menu passed over count=<n>`.
  The note that opens by the pointer on the first spoken word waits only for a window that may hold a menu.
  It takes no keys, so a window over a pin does not hold it back. While a window that may hold a menu is up,
  each word heard starts a new look. The pin's place above the windows (`overMenus`) counts every such window.
- A pin goes from the surface to its window without leaving the screen: an area's as the button comes up,
  and one placed over a menu once the menu has closed (`LiveInk+HandOff.swift`). The two are different
  windows, and what a window's overlay draws can reach the display a refresh or two after a change on the
  surface does. Taken off the surface in the turn that drew it on the overlay, the pin was missing for a
  frame in 27 of 32 releases on a window with no mark, and in 5 of 18 on one with pins (filmed at 60 Hz,
  2026-12-25). So the surface keeps its drawing, and the overlay draws its own at an opacity too low to see.
  Several pins drawn for the first time in one refresh miss a frame, so `HeldPins` draws one a refresh, in number
  order, from the third refresh on, since a comment's field opens in the first two. Each pin's hand-off waits for its own. Pins that Don't send puts back come the same way, under their copies.
  Pins that stay on the screen when their window closes have no copy to wait under, so they are drawn at once.
  Six refreshes later, and once the marker has stopped growing, the two cross in twelve steps, one a refresh
  (`PinCrossing`, with the strengths of `CopyCrossing`). Swapped in one refresh, the pin was missing for a frame in 20 of 108 releases, 19 of them
  while its marker still grew (filmed at 60 Hz, 2026-12-30). In small steps a copy that shows late is a step behind.
  The display can show the two copies of a pin that moves apart, so they cross only once its window has stood still for
  six refreshes. A window that moves as they cross ends it at once: past the middle the pin goes to its window, and before
  it the surface's copy is whole again and waits. The surface's drawing goes under its other marks at the release,
  where the overlay is, so the two look the same when they change places. The surface stays at the inking
  level until then, since a window of Vignette's own can be above its resting level.
  The mark itself is on the window from the release on, so a click, the comment field, VoiceOver and `[state]`
  find one pin. Meanwhile the surface's drawing moves with the window, fades when the pin goes, and is the pin's
  drawing again when its window closes and the pin stays on the screen.
- Inking never covers the stack or the annotator. The chord does nothing while
  `ThumbnailController.holdsScreen`, and either coming up while it is held ends the inking
  (`onTakesScreen`). A chord let go during a press keeps the overlays raised until the button is up,
  read from the button's state as well as the release.
