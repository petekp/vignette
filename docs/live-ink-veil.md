# Live ink's veil

The veil dims the display a person draws a box on, but for what is in the box, so the box is what stands out. The rest of
live ink's rules, and which file owns which part, are in `docs/live-ink.md`.

## When it shows

- **Only a box the person draws dims the page.** A click on a point dims nothing, and lifts a veil that is up for an
  earlier box, since the person has turned to another place. A box is a drag at least `smallestRectangle` on each side,
  the rule that decides whether an area or a point is placed. A drag that has not grown to that, or has shrunk back,
  has no veil (`LiveVeil.rest`). Boxes and marks an agent draws never dim, and neither does an answer's shape that a
  click picks.
- It comes in as the box is drawn, and what is clear follows each step of the drag. A box moved or resized while the veil is still up for it
  takes the clear part with it.
- Every box the person has drawn and not sent stays clear, on the display the newest one is on, unless another window
  covers it. A further box brings a new veil in while the one before it fades (`LiveInk.showVeil`).
- `LiveVeilOpening` owns what is clear: the boxes, and nothing else. The Annotation Studio makes its opening the same way.
- The page between a box and its comment field is dimmed. The unsent pins, the field and the sessions an `@` lists are in
  front of the veil, so none of them needs a clear place.
- It lifts at the first letter typed or composed, or the first word heard, since the page must be readable while the person
  writes. It also lifts when the field closes, goes to another pin or is sent, when one of the boxes
  it leaves clear goes, when the window of one moves, resizes, minimises or leaves the screen, and on another Space. An answer's first words, or why an ask
  failed, lift it, since a reply may be on a window whose overlay is under it. Don't send lifts it as the pins fly home, since it is
  for a newer box and would dim them. Words that stream in later and the stops of a tour do not
  (`LiveVeil.answerCame`). A letter typed or composed in an answer's Reply lifts it too. Letting go of the chord with the field
  empty leaves it up. It does not come back for the pin it lifted from.
- It lifts when another app comes to the front with the field still empty, by a click, Command-Tab or the Dock
  (`LiveVeilAppWatch`). The empty comment stays where it is. macOS does not say how an app came forward, so one that
  brings itself forward counts too. A click in the app that is already in front does not. These do not count either:
  - The app of the window the pin was placed on, when it comes forward within half a second of the placing. Later
    it counts, since the person went there.
  - An app Vignette hands the keys back to, within half a second of handing them back.
  - Vignette itself, and macOS's own permission prompts.
  - Any app while a box is still being dragged.
- It goes at once, with no fade, and its windows close when macOS starts a screenshot of an area or a window
  (`LiveVeilScreenshotWatch`), so the picture of an area is not darkened and macOS 15's window
  picker does not take the veil. macOS 27's picker passes over the veil, heard or not, as it does live ink's other
  windows (`docs/live-ink-surfaces.md`).
  - The person's own shortcuts count: the ones Keyboard settings has for a selection, saved or copied, and for the
    Screenshot app. A listening tap hears the key about 60 ms before macOS shows anything (measured on macOS 15 in a
    VM). Without access to listen to keys, only the next sign is left.
  - macOS's process for screenshots starting counts too, for the Screenshot app opened from the Dock or Spotlight. It
    keeps running for a while after a screenshot, so opening the app twice in a row keeps the veil the second time.
  - A picture of the whole screen has no picker, so the veil stays and is in it.
- A pin placed with words, said before it was there, gets none.
- It covers the display the pin's tip is on, and no other.
- It is 20% dark over a light page and 42% over a dark one (`liveInkVeilLight`, `liveInkVeilDark`). The page
  round the newest box decides, by `InkBackdrop`'s reading and the limit the packet uses for dark.

## Where it is in the windows

- It has a window per display, `LiveVeilPanel`, which exists only while the chord is held or a veil shows. The
  surface that holds the pins cannot draw it: that window rises over menus with the chord, drops when the chord
  comes up, and closes once its pin is on a window. A window's overlay covers only its own window.
- The panel is at level 1, under menus, the menu bar and the Dock, which stay as they are. The stack and the
  annotator are over it.
- **The overlay of a window that holds an unsent pin is in front of the panel while a veil shows**, at level 1
  (`LiveWindows.riseOverVeil`). The comment field and the sessions an `@` lists hang from the overlay and rise with it.
  - It rises as the veil comes up, as a pin is placed and as the field is hung on the veil's pin, which may go onto its
    window only once a menu has closed. Each time it is ordered in front again, since a panel that came up meanwhile is
    over it.
  - All the marks of that window rise, since they share the overlay. At level 1 they are over other apps' windows too. So an overlay stays under
    the panel when another window covers one of its marks, which would show through it. The new pin does not count, since
    the person has just drawn it over whatever is there. The pin and the field are dimmed with the page then.
  - It goes back above its window once nothing of the veil shows (`LiveVeil.onGone`, `LiveWindows.sinkFromVeil`), not
    as the veil starts to lift: the pin would darken for the length of the fade.
  - It goes back sooner when a window that was not over its marks as it rose covers one of them (`Lift.ends`), and when
    its own window leaves the screen.
  - On a window of Vignette's own the overlay is a child window, which AppKit keeps with its parent whatever level it is
    given. So it leaves its window while it is raised, and becomes its child again as it goes back. On a floating window
    the overlay is over the panel as it is, and nothing changes.
  - An overlay is clear to presses at any level.
- A surface at level 1 has to be over the panel. macOS puts a new window, and one whose level drops, on its own
  terms: a new panel comes up in front, and a surface that drops from `.screenSaver` lands behind. So
  `LiveInk.keepSurfacesOverVeil` and `LiveInkOverlay.raise` put the surfaces back in front. An overlay that
  floats as its app comes forward goes under those over the veil, and `LiveInk.keepVeilOverWindows` puts the panel between them.
- The panels go up as the chord goes down. An ask lists the windows to leave out of its picture before it takes
  the picture, so a panel that came up in between would be in it.
- Pictures an ask sends, and the brightness the pins' colours are chosen from, leave Vignette's windows out.
  The person's own picture of the whole screen, and a recording, show the veil.

## Drawing it

- A box is clear with a margin of 3 pt, for the half of its outline outside its edge, and the dark is whole 11 pt from it.
  Where the edges of two boxes meet, their darkness is multiplied, which rounds the corner between them.
- `LiveVeilDrawing` draws one veil, in points of the view it is in, and knows nothing of live ink, so the Annotation
  Studio and live ink's demo (`InkDemoVeil`, `docs/rules/ink-demo.md`) use it too.
- `LiveVeilPicture` cuts the display along each box's edges. Along a band between two edges the darkness does not
  change, so one texel is stretched over it. Where the dark is whole there are flat plates, where the page is clear there
  is nothing, and the rest are tiles that show parts of one small picture. No part is over another.
- Core Animation stretches and fades them. The main thread works out the parts for each step of a drag and does nothing
  between steps, so it needs no display link. While a lone box is dragged the picture stays the same, and only frames
  move. A mask, a gradient over the whole display or group opacity would each add a pass over every pixel of the screen.
  With one or two boxes a step took 0.3 ms at most, and 2.3 ms with ten (a debug build on an M5, 2026-12-26).
- `[live-ink] veil lifted` logs how many steps the veil took and the slowest one's time on the main thread.
  Core Animation's own commit is not in that time.
