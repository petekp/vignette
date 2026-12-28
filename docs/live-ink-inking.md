# Live ink: the chord, the pointer field and marks

The chord, the pointer field, and how ink and an agent's shapes are drawn. The rest of live ink's rules, and which file owns which part, are in `docs/live-ink.md`. A person's pins are in `docs/live-ink-pins.md`.

- The chord is `HeldChord`, a pure value with tests: exactly its pair, ended by any key or another
  modifier (but for what is typed in the note, `docs/live-ink-typing.md`), and not begun again until its modifiers are let go, so a window manager's ⌃⌥-arrow
  never inks, and neither does letting go of ⌘ out of ⌘⌃⌥. `ModifierChord` hears the modifiers
  through a listen-only event tap, or through NSEvent monitors when the app may not listen to keys,
  and the chord closes Vignette's own open menu before inking starts. A key another app takes as a shortcut
  reaches no event monitor (measured with a Carbon hotkey), so `ModifierChord` reads keys and the
  pair's modifiers from the HID state every 50 ms while it is held: a release no monitor
  heard still ends it, as do sleep and a switch to another user. It has no hold threshold; the
  pointer field waits `ui.liveInkFieldDelay` instead, or shows at the first press, and the focus
  and the backdrop's capture wait with it. An overlay never becomes key.
- While inking, the pointer is the annotator's Comment cursor (`EditorView.cursor(.comment)`), in the colour of
  a person's pins, over any app (`LiveInkCursor`). It shows after `ui.liveInkFieldDelay` or at the first
  press, and stays through a drag. Over the comment field's words it is a text cursor, and over the rest of
  the note, the sessions an `@` lists and a reply it is an arrow (`LiveInk.cursorOverNotes`).
  macOS takes a cursor only from the app in front, so Vignette turns on the window server's private
  `SetsCursorInBackground` for as long as it holds the pointer. Left on, the last cursor set stayed over
  other apps in 3 of 6 tries in the VM. So every way out of inking turns it off (`stopInking`), and so do
  a tap macOS turned off and a screenshot's picker starting, each for the rest of the hold. macOS drops it with
  a process that exits. The app under the pointer goes on setting its own cursor, so a display link on a thread of its own
  sets this one again at each refresh: a set waits for the window server, and opening the comment field
  keeps the main thread busy. Without the private call the pointer stays an arrow, comments work, and
  the log says so once.
- While inking, the pointer field says the screen takes pins (`PointerField`, a Metal layer under
  the marks). It is a ring round the pointer,
  Lamp: a soft pool of light in the ink's
  colours, the ice over dark content and deep blue over light, that breathes, brightens with the
  pointer's speed and has light drifting inside it. The lamp
  draws no picture of the screen, so the field never starts Screen Recording.
  It is centred a little below and right of the arrow's tip, round the arrow's middle, and macOS
  draws the real arrow above it. It grows in as it shows, tightens and brightens while the button
  is down, and stretches along the way it moves. Each refresh the field reads the pointer and the
  button from its display link (`LiveInkTap.pointer`, `LiveInkTap.isButtonDown`), so the
  ring is sprung towards where the pointer is then, not where the last event put it. Its motion is
  a pure value, `PointerFieldMotion`.
- The field fades in from its first frame. It draws only from its display link: drawing on each
  frame's arrival starved the main thread until the app hung. The ring has a layer only as big as it
  can reach, moved with it and presented in the same transaction, so a frame draws a few hundred
  points square rather than the screen. Its numbers are in the Pointer section of Tweak UI
  (`ui.liveInkField*`, `ui.liveInkLamp*`).
  `LiveInk.holdField` is the one place that holds the field up: on the surfaces taking presses while
  the chord shows it. An overlay closes only once its
  field has faded out (`PointerField.whenHidden`).
- Marks are `Mark`s in global top-left points at a `pointScale` of 1. The person's are
  pins. Marks leave the screen as a session takes their pins, as their answer closes, with Esc, or with their
  window. A click never erases one.
- Ink (`InkMarkLayer`) is a filled outline whose width follows the hand: wider where it slowed, read from
  the spacing of the pointer's events before smoothing (`InkHand.stroke`). It tapers where the pen
  landed and, on a loop, where it lifted. No press on the screen draws it. It shows where the
  pointer rests on an answer's shape that a click would make the person's, in the title of setup's live ink page, in
  the Live Ink tab's masthead and in the tweak panel's samples.
  A gel layer's
  resize goes in the same transaction as the drawing for its new size (`InkMarkLayer.changingGel`):
  a resize committed on its own put the old drawing over the new frame for one refresh, a flash of
  the whole line each time a pen's layer grew a step (measured 2026-10-25). It is gel
  (`InkGel`) in the pins' look (`docs/rules/pin-gel.md`): blue (`ui.inkGelLight`) over dark content, and turned part of the way to
  the deep blue over light, with a dark band along its edges on content between. In the masthead the stroke settles onto the shape it became on a
  spring (`InkSettle`), each point keeping its width, so the ellipse or arrow still looks drawn by
  hand. `ui.inkSettle` is the spring's length and `ui.inkSettleBounce` how far it swings past the
  shape. The line's end lets go first, and its start `ui.inkSettleStagger` later. A shape that
  changes while the line settles, as a tweak can change it, adds its own offset, so the line carries
  on from where it is. An `InkHand` holds a mark's widths and where each point
  sits on the shape, and `LiveMarksLayer.show` takes one for each mark a hand drew (`hands:`). A mark no hand drew, such as
  the ink over an answer's shape, gets an even hand that starts at its upper left (`InkHand.even`)
  and draws itself on.
- A stroke has one colour along its whole length, chosen from what is behind it (`InkContrast`,
  `InkBackdrop`). Its first colour shows at once. A change, when the screen is read again or the pen
  crosses onto other content, fades over `ui.inkGelColourFade` (0.5 s) on a critically damped spring
  (`InkColourFade`). Each
  drawing of the stroke steps it, so a change that comes mid-fade turns it round from where it is. The
  drawing that starts a fade keeps the clock running, even with the pointer at rest (`InkClock`). The motion scale shortens the fade, and Reduce Motion makes it
  instant. A mark laid out again, by a tweak or a new shape, fades to its new colour.
- An agent's rectangle, ellipse or arrow is drawn as light, not ink (`LightMarkLayer`): a core that
  is lighter along its middle, a bloom cast by two shadows, and while it draws itself on, a glint
  at its head. The bloom settles over `LiveMarksLayer.lightSettle` once it has drawn on. The overlay
  cannot add light to another app's pixels, so the window behind decides the form. The ask's
  capture keeps a coarse grid of its luminance (`LivePacket.Luminance`). A shape whose surroundings
  average 0.45 or less (`LivePacket.Luminance.dark`) gets a white core, a rim of its colour and a glow;
  over a lighter window its core darkens towards the edge and the bloom tints what is behind. A
  click would make it the person's pin, so while the pointer rests on it the light gives way to the
  person's ink. The person's pins are gel, so the material says who drew a mark as the colour
  does.
- While an ask waits, its pins, its note and its popover carry the thinking light
  (`docs/live-ink-thinking-light.md`).
- `vignette://live-ink-clear` takes every mark off the screen. `live-ink-stroke?points=x,y;x,y` (debug) presses
  at the first point, drags through the rest and lets go, whether the stack is up or not, so a script can test
  without posting input. One point is a click. It answers what the press did: `placed point`, `placed area`,
  `opened <number>`, `picked <shape>` or `nothing`. `[state]` has a `liveInk` section: `on`, `inking`, `chord`, `pair`,
  the surfaces with their frames, whether each is on the active Space and how many marks it has, and
  every mark once with its frame, and `pins`: each pin's number, how many words it has, whether it was sent and
  whether the field is on it.
