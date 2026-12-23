# Live ink: the chord, the pointer field and marks

The chord, the pointer field, and how the person's ink and an agent's shapes are drawn and erased. The rest of live ink's rules, and which file owns which part, are in `docs/live-ink.md`.

- The chord is `HeldChord`, a pure value with tests: exactly its pair, ended by any key or another
  modifier (but for what is typed in the note, `docs/live-ink-typing.md`), and not begun again until its modifiers are let go, so a window manager's ⌃⌥-arrow
  never inks, and neither does letting go of ⌘ out of ⌘⌃⌥. `ModifierChord` hears the modifiers
  through a listen-only event tap, or through NSEvent monitors when the app may not listen to keys,
  and the chord closes Vignette's own open menu before inking starts
  (`docs/live-ink-menu-chord-2026-11-16.md`). A key another app takes as a shortcut
  reaches no event monitor (measured with a Carbon hotkey), so `ModifierChord` reads keys and the
  pair's modifiers from the HID state every 50 ms while it is held: a release no monitor
  heard still ends it, as do sleep and a switch to another user. It has no hold threshold; the
  pointer field waits `ui.liveInkFieldDelay` instead, or shows at the first press, and the focus
  and the backdrop's capture wait with it. An overlay never becomes key. Erasing
  is a tap on a mark with the chord held, not a key: Vignette sees a key but cannot keep it from the
  frontmost app, where ⌃⌥⌫ deletes a word.
- While inking, the pointer field says the screen takes ink (`PointerField`, a Metal layer under
  the marks; `docs/live-ink-cursor-2026-10-10.md`). It is a ring round the pointer.
  Nothing follows the pen while it draws. It is Lamp, a soft pool of light in the ink's
  colours, the ice over dark content and deep blue over light, that breathes, brightens with the
  pointer's speed and has light drifting inside it
  (`docs/live-ink-lamp-and-stroke-colour-2026-10-12.md`). The lamp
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
  `LiveInk.holdField` is the one place that holds the field up: on the surfaces taking ink while
  the chord shows it. An overlay closes only once its
  field has faded out (`PointerField.whenHidden`).
- Marks are `Mark`s in global top-left points at a `pointScale` of 1. `InkStroke` reads a stroke: a loop is the ellipse round it, and any other stroke the editor's freehand arrow
  (`Mark.Arrow.freehand`, at the editor's tolerances). A stroke under `ui.shortestArrow` is a tap,
  which erases the topmost mark whose stroke it is within `LiveInk.eraseReach` of, measured as the
  editor measures (`EditorGeometry.strokeDistance`), or else the smallest ellipse it is inside. The
  reach is wider than the editor's, since nothing shows which mark a tap would erase.
- The person's marks are ink (`InkMarkLayer`), and so is the stroke being drawn, on every screen it
  crosses. Ink is a filled outline whose width follows the hand: wider where it slowed, read from
  the spacing of the pointer's events before smoothing (`InkHand.stroke`). It tapers where the pen
  landed and, on a loop, where it lifted. The pen keeps `ui.inkLengthDiagonals` (2) diagonals of the
  screen the stroke began on, about 3600 pt on a 1512 by 982 pt screen, so a loop can go round as much
  of a large screen as of a small one. Past that the start recedes as the pen goes on, tapering where
  it now starts, and the mark is made from what is still drawn (`InkHand.trailing`).
  The pen's layer then draws only that part of its settled line and shrinks to it. A gel layer's
  resize goes in the same transaction as the drawing for its new size (`InkMarkLayer.changingGel`):
  a resize committed on its own put the old drawing over the new frame for one refresh, a flash of
  the whole line each time a pen's layer grew a step (measured 2026-10-25). It is opal gel
  (`InkGel`): its colour follows what is behind it, ice over dark content and deep blue over light,
  and a shimmer of light runs along it. On release the stroke settles onto the shape it became on a
  spring (`InkSettle`), each point keeping its width, so the ellipse or arrow still looks drawn by
  hand. `ui.inkSettle` is the spring's length and `ui.inkSettleBounce` how far it swings past the
  shape. The line's end lets go first, and its start `ui.inkSettleStagger` later. A shape that
  changes while the line settles, as a tweak can change it, adds its own offset, so the line carries
  on from where it is. `LiveInk.hands` keeps each mark's `InkHand`, its widths and where each point
  sits on the shape, for as long as the mark is on the screen. A mark no hand drew, such as an
  answer's mark the person picked, gets an even hand that starts at its upper left (`InkHand.even`)
  and draws itself on. Ink drawn with the chord held is pending until the pen holds still, and a
  light runs back along it meanwhile (`docs/live-ink-note.md`).
- A stroke has one colour along its whole length, chosen from what is behind it (`InkContrast`,
  `InkBackdrop`). Its first colour shows at once. A change, when the screen is read again or the pen
  crosses onto other content, fades over `ui.inkGelColourFade` (0.5 s) on a critically damped spring
  (`InkColourFade`). The spring moves through the looks between the two colours evenly
  (`InkGel.lookShare`), so the look changes at the spring's pace. Each
  drawing of the stroke steps it, so a change that comes mid-fade turns it round from where it is. The
  drawing that starts a fade keeps the clock running, even with the pointer at rest (`InkClock`). The motion scale shortens the fade, and Reduce Motion makes it
  instant. The mark a stroke becomes starts at the pen's colour (`InkMarkLayer.lifting`), and a mark
  laid out again, by a tweak or a new shape, fades to its new colour.
- An agent's rectangle, ellipse or arrow is drawn as light, not ink (`LightMarkLayer`): a core that
  is lighter along its middle, a bloom cast by two shadows, and while it draws itself on, a glint
  at its head. The bloom settles over `LiveMarksLayer.lightSettle` once it has drawn on. The overlay
  cannot add light to another app's pixels, so the window behind decides the form. The ask's
  capture keeps a coarse grid of its luminance (`LivePacket.Luminance`). A shape whose surroundings
  average 0.45 or less (`LivePacket.Luminance.dark`) gets a white core, a rim of its colour and a glow;
  over a lighter window its core darkens towards the edge and the bloom tints what is behind. A
  tap would make it the person's, so while the pointer rests on it the light gives way to the
  person's ink. The person's marks stay ink, so the material says who drew a mark as the colour
  does (`docs/live-ink-look-2026-10-07.md`).
- While an ask waits, its ink, its note and its popover carry the thinking light
  (`docs/live-ink-thinking-light.md`).
- `vignette://live-ink-clear` erases every mark, and `live-ink-stroke?points=x,y;x,y` (debug) takes
  a stroke as if by hand, whether the stack is up or not, so a script can test without posting
  input; it answers what the stroke did. `[state]` has a `liveInk` section: `on`, `inking`, `chord`, `pair`,
  the surfaces with their frames, whether each is on the active Space and how many marks it has, and
  every mark once with its frame.
