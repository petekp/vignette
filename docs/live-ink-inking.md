# Live ink: the chord, the pointer and marks

The chord, the pointer while it is held, and how ink and an agent's shapes are drawn. The rest of live ink's rules, and which file owns which part, are in `docs/live-ink.md`. A person's pins are in `docs/live-ink-pins.md`.

- The chord is `HeldChord`, a pure value with tests: exactly its pair, ended by any key or another
  modifier (but for Esc, the Z of Undo, and what is typed in the note, `docs/live-ink-typing.md`), and not begun again until its modifiers are let go, so a window manager's ⌃⌥-arrow
  never inks, and neither does letting go of ⌘ out of ⌘⌃⌥. `ModifierChord` hears the modifiers and the keys
  through a listen-only event tap, and a key it hears ends the hold at once, a shortcut another app takes too. When the
  app may not listen to keys, NSEvent monitors hear the modifiers, and no monitor hears such a key.
  The chord closes Vignette's own open menu before inking starts. The tap misses a key that another program's tap
  takes before it, and every key while a password field has them (Secure Event Input). So `ModifierChord` also reads the last
  key and the pair's modifiers from the HID state every 50 ms while it is held, and `keyWentDown` decides from both.
  macOS 27.3 updates that key only twice a second: a key only the HID state has ends the hold up to
  half a second late there, and one pressed within half a second of the pair may not end it. A release nothing
  heard still ends the hold, as do sleep and a switch to another user. macOS can lose the release while the main thread is
  behind, so the pair is read every 50 ms after a key has ended the hold too, until it is up. Without that the next hold
  would ink nothing. It has no hold threshold; the
  pointer waits `ui.liveInkFieldDelay` instead before it changes, or changes at the first press, and the focus
  and the backdrop's capture wait with it. An overlay never becomes key.
- While the chord is held, `InkGelWarmth` commits a one-pixel clear on the gels' queue as the hold begins and every 0.5 s.
  Without it, a pin placed after a rest holds the main thread for 3 to 10 ms (`GelDrawable.show`). A clear just before the pin
  is too late, and one 20 ms before it is enough. `startInking` and `stopInking` are its only callers, so nothing
  runs once the hold ends. `gelClears` in `[state]` counts them. A pin already on screen that changes after a rest with the
  chord up still waits, so its first frame can be late.
- While inking, the pointer is the annotator's Comment cursor (`EditorView.cursor(.comment)`), in the colour of
  a person's pins, over any app (`LiveInkCursor`). It shows after `ui.liveInkFieldDelay` or at the first
  press. A press that starts a comment takes the small marker off it, and the cross is left alone until the button is up
  (`docs/live-ink-pins.md`). Then the next marker grows out of its tip in the cursor's own picture (`PointerMarkerGrowth`),
  once the comment's marker has grown (`PinLift.isOneGrowing`), or after Esc once it has faded, so that two never grow side by side. Over the comment field's words it is a text cursor, and over the rest of
  the note, the sessions an `@` lists and a reply it is an arrow (`LiveInk.cursorOverNotes`).
  macOS takes a cursor only from the app in front, so Vignette turns on the window server's private
  `SetsCursorInBackground` for as long as it holds the pointer. Left on, the last cursor set stayed over
  other apps in 3 of 6 tries in the VM. So every way out of inking turns it off (`stopInking`), and so do
  a tap macOS turned off and a screenshot's picker starting, each for the rest of the hold. macOS drops it with
  a process that exits. The app under the pointer goes on setting its own cursor, so a display link on a thread of its own
  sets this one again at each refresh: a set waits for the window server, and opening the comment field
  keeps the main thread busy. Without the private call the pointer stays an arrow, comments work, and
  the log says so once.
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
  (`InkGel`, `GelLook`), whose look six knobs turn, `ui.gelPlump` to `ui.gelQuiet` (`GelKnob`): blue (`ui.inkGelLight`) over dark content, and turned part of the way to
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
  drawing that starts a fade keeps the clock running (`InkClock`). The motion scale shortens the fade, and Reduce Motion makes it
  instant. A mark laid out again, by a tweak or a new shape, fades to its new colour.
- An agent's rectangle, ellipse or arrow is drawn as light, not ink (`LightMarkLayer`): a core that
  is lighter along its middle, a bloom cast by two shadows, and while it draws itself on, a glint
  at its head. The bloom settles over `LiveMarksLayer.lightSettle` once it has drawn on. The overlay
  cannot add light to another app's pixels, so the window behind decides the form. The ask's
  capture keeps a coarse grid of its luminance (`LivePacket.Luminance`). A shape whose surroundings
  average 0.45 or less (`LivePacket.Luminance.dark`) gets a white core, a rim of its colour and a glow;
  over a lighter window its core darkens towards the edge and the bloom tints what is behind. A
  click would make it the person's pin, so while the pointer rests on it the light gives way to the
  person's ink. The person's pins are glass, so the material says who drew a mark as the colour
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
