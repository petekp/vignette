# Live ink: typing with the keys still held

A person can type in the note while they hold live ink's chord. The rest of live ink's rules, and which
file owns which part, are in `docs/live-ink.md`.

- `LiveKeyTap` is an active event tap. While it is on, a key pressed under the chord goes on without the
  chord's modifiers, so ⌃⌥H reaches the note as H. It changes only an event's modifiers. It never holds a
  key back, drops one or makes one.
- Every app's keys go through an active tap, so `LiveInk.holdKeyTap` keeps it on only while all of these hold.
  The note's window is Vignette's key window, or the list of targets opened from it is up. A modifier of the
  chord has been down since the chord began. And this hold has placed or opened a pin, or pressed on the field: until then a key
  pressed over an older note is a shortcut's.
- It stays on with one of the two modifiers let go, since a letter typed before the other comes up would be
  a shortcut, and ⌃H deletes.
- The note turns it off before it gives the keys back (`onKeysLeaving`), as Return does, so the next
  letter reaches the app in front unchanged. Anything else that takes the keys is seen before the next wait of the main run loop.
  A key pressed before then, as while the main thread hangs, still loses the chord's modifiers.
- It ends itself, on its own thread, when an event says both modifiers are up, when the keyboard has read
  as let go for a second with no such event, and when macOS turns it off. It is then not made again until
  the chord is pressed again, and neither is one whose hold Esc cancelled. When macOS refuses or ends it, a key
  ends the hold, as it does with no note.
- `FieldKeys` decides for each key, as a pure value (`LiveKeyTapTests`). It leaves alone a key with none of
  the chord's modifiers, and a key with another modifier that is not Shift, which is a shortcut. Esc keeps the
  chord while its hotkey is held with it (`docs/live-ink-esc.md`), and loses a Shift that joined.
- The letter is the one the keyboard layout in use gives with no modifier. The tap sets no text on the
  event: the app that gets a key works its letter out from the key code, the modifiers and the layout.
  The unit test covers five keys in the layout in use on the Mac that runs it. Dead keys and input methods
  are not tested.
- A key that lost the chord's modifiers does not end the chord. The tap notes when it went down, and
  `ModifierChord` counts only keys after that (`lastFieldKey`). Shift may join the chord meanwhile, for a
  capital. Any other modifier still ends it.
- Down opens the list of targets, which needs the pointer, so it ends the hold as a shortcut's key does
  (`ModifierChord.cutShort`).
- With ⌃⇧ or ⌥⇧ no capital can be typed until both are up, since Shift is taken off. With ⌃⌘ or ⌥⌘, ⌘Return
  is Return and ⌘V is V until both are up, and so is a ⌘V another program posts then. With the others, a
  shortcut that adds ⌘, such as ⌘V, needs the chord up.
- `[state] liveInk.keyTap` is whether it is on. The log says `[live-ink] key tap on` and `off`, with why.
