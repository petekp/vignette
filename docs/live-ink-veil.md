# Live ink's veil

The veil dims the display a person comments on, but for a soft opening round the pin being placed and its
comment field. The rest of live ink's rules, and which file owns which part, are in `docs/live-ink.md`.

## When it shows

- With a drag it comes in as the area is drawn, and the opening is the area, following each step. With a click
  it comes in as the pin blooms, and the opening is a circle round the pin. A further pin brings a new veil in
  while the one before it fades, so there is one opening, at the newest place (`LiveInk.showVeil`).
- It lifts at the first letter typed or composed, or the first word heard, since the page must be readable while the person
  writes. It also lifts when the field closes, goes to another pin or is sent, when its pin goes, when the pin's window
  moves, resizes, minimises or leaves the screen, and on another Space. An answer's first words, or why an ask
  failed, lift it, since a reply on a window is under it. Words that stream in later and the stops of a tour do not
  (`LiveVeil.answerCame`). A letter typed in an answer's Reply lifts it too. Letting go of the chord with the field
  empty leaves it up. It does not come back for the pin it lifted from.
- It lifts when another app comes to the front with the field still empty, by a click, Command-Tab or the Dock
  (`LiveVeilAppWatch`). The empty comment stays where it is. macOS does not say how an app came forward, so one that
  brings itself forward counts too. A click in the app that is already in front does not. These do not count either:
  - The app of the window the pin was placed on, when it comes forward within half a second of the placing. Later
    it counts, since the person went there.
  - An app Vignette hands the keys back to, within half a second of handing them back.
  - Vignette itself, and macOS's own permission prompts.
  - Any app while an area is still being dragged.
- It goes at once, with no fade, and its windows close when macOS starts a screenshot that can pick a window
  (`LiveVeilScreenshotWatch`). That picker takes the window whose pixels are under the pointer, at any level, so it
  would take the veil's. No window property was found that keeps the veil out of the picker and in recordings.
  - The person's own shortcuts count: the ones Keyboard settings has for a selection, saved or copied, and for the
    Screenshot app. A listening tap hears the key about 60 ms before macOS shows anything (measured on macOS 15 in a
    VM). Without access to listen to keys, only the next sign is left.
  - macOS's process for screenshots starting counts too, for the Screenshot app opened from the Dock or Spotlight. It
    keeps running for a while after a screenshot, so opening the app twice in a row keeps the veil the second time.
  - A picture of the whole screen has no picker, so the veil stays and is in it.
- A pin placed with words, said before it was there, gets none.
- It covers the display the pin's tip is on, and no other.
- It is 20% dark over a light page and 42% over a dark one (`liveInkVeilLight`, `liveInkVeilDark`). The page
  round the pin decides, by `InkBackdrop`'s reading and the limit the packet uses for dark.

## Where it is in the windows

- It has a window per display, `LiveVeilPanel`, which exists only while the chord is held or a veil shows. The
  surface that holds the pins cannot draw it: that window rises over menus with the chord, drops when the chord
  comes up, and closes once its pin is on a window. A window's overlay covers only its own window.
- The panel is at level 1, under menus, the menu bar and the Dock, which stay as they are. The stack and the
  annotator are over it.
- **A pin on a window, its comment field and the sessions an `@` lists are under the panel.** They read as
  above it because the opening keeps them fully clear: `LiveVeilOpening.taking(in:)` widens it for the field
  and the list. Whatever else comes up beside the field while the veil shows needs the same.
- A surface at level 1 has to be over the panel. macOS puts a new window, and one whose level drops, on its own
  terms: a new panel comes up in front, and a surface that drops from `.screenSaver` lands behind. So
  `LiveInk.keepSurfacesOverVeil` and `LiveInkOverlay.raise` put the surfaces back in front. A window's overlay that
  floats as its app comes forward lands in front too, and `LiveInk.keepVeilOverWindows` puts the panel back over it.
- The panels go up as the chord goes down. An ask lists the windows to leave out of its picture before it takes
  the picture, so a panel that came up in between would be in it.
- Pictures an ask sends, and the brightness the pins' colours are chosen from, leave Vignette's windows out.
  The person's own picture of the whole screen, and a recording, show the veil.

## Drawing it

- `LiveVeilDrawing` draws one veil, in points of the view it is in, and knows nothing of live ink, so the Live Ink tab's
  masthead can use it. It is four flat plates round a stretched picture of the soft edge. Live ink's demo draws its veil
  with it and takes `LiveVeil`'s times (`InkDemoVeil`, `docs/rules/ink-demo.md`), so a change to either shows there too.
- Core Animation moves it. The main thread sets a few layers' frames for each step of a drag and does nothing
  between steps, so it needs no display link. A mask, a gradient over the whole display or group opacity would
  each add a pass over every pixel of the screen.
- The edge's picture is drawn once, off the main thread, as the chord first goes down.
- Once the pin is placed, the opening takes in the field's place, also while the field waits for a window over the menu
  bar's level. A veil with the wider opening fades in over the one before, in the time the field takes to fade in. On a
  spring, the soft edge crossed the field as it faded in, and on a black page its far end stayed darker for 0.15 s.
- With Reduce Motion on, the opening keeps its size as the veil comes in.
- `[live-ink] veil lifted` logs how many steps the veil took and the slowest one's time on the main thread.
  Core Animation's own commit is not in that time.
