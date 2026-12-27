# Live ink: typing in the field as it opens, and with the keys still held

A person can type in the note from the click that places its pin, and while they hold live ink's chord. The
rest of live ink's rules, and which file owns which part, are in `docs/live-ink.md`.

- `LiveKeyTap` is an active event tap on the keys. Every app's keys go through it, so `LiveInk.holdKeyTap` keeps
  it on only while inking, while keys wait for the field, and while the field has the keys with a modifier of
  the chord down. Until a press it passes every key on unchanged, so a key pressed with the chord is a shortcut's,
  as a window manager's ⌃⌥← is.

## Before the field has the keys

- From a press on until the field it opens has the keys, every key it has a use for waits, with the chord held or let go
  (`WaitingKeys`, a pure value). `LiveInkTap` starts the wait in its own callback, on the thread the two taps
  share, so a key right behind the press waits too. With no `LiveInkTap`, the overlay's press starts it.
- Once the field has the keys, `typeWaitingKeys` types the waiting ones into it in order, without the chord's
  modifiers. A key typed meanwhile goes behind them. When none is left, the next key goes on by itself.
- A key the field has no use for never waits: a function key, a key of an Apple keyboard's top row such as Mission Control,
  Globe with a letter, or ⌃ with an arrow, Space, a digit or a letter that edits no text (`UnusedFieldKeys`). It goes on at once, as it was pressed, to the app in front, which has the keys until the
  field takes them. Posted later, it would come to the comment. So it can pass a key that waits and then goes back. A key with ⌥ and no ⌃ stays the
  comment's when it types something, so a dead key does, and so does ⌥Space, which types a space. A launcher on ⌥Space does not
  open from a press made while keys wait.
- A press that comes while keys wait starts its own wait, and the earlier keys go to their own pin first: typed into
  its field when that has the keys, or added to its words while a menu still keeps the field from opening
  (`WaitingKey.words`). Down there opens the
  list of targets, which ends the hold, so the second press starts no pin and the list stays up. The taps hand everything to the
  main thread in one order and off the main queue (`EventTapThread.onMain`), which would run nothing while that list is up. Added so, a delete takes a letter away, and Return, an arrow, a ⌘ shortcut and a dead key's accent do nothing.
- A menu that does not close would take the keys. They are added to the words of the comment open under it instead.
- A press that opens no field, as one on a sent pin or on a reply, gives its keys to the field that has the keys,
  or back to the app in front. They go back as they were pressed, in order, posted at the session's taps and
  marked so the tap passes them on. A key typed before the last of them has passed is posted behind them. That ends
  the chord, as a shortcut's key does. The release of a key the field took, such as the Return that sent it, is dropped.
- Keys wait up to `WaitingKeys.limit` after the button comes up, checked every 0.25 s on the tap's thread. The field
  opens over a menu only once the menu has closed, which takes up to about 1.3 s. After the limit the keys go back
  as above, and a field that opens later gets only what is typed from then on.
- Esc never waits. It goes on with the modifiers its hotkey is held with, and the keys typed for the press or the
  pin it takes back go with it.
- A key pressed with the chord and another modifier than Shift never waits: it is a shortcut. With the
  chord up, a ⌘ key waits only when the note or Vignette's main menu has that shortcut.
- While Secure Event Input is on the tap hears no key, so none waits.

## With the chord held

- While the note has the keys, a key pressed under the chord goes on without the chord's modifiers, so ⌃⌥H
  reaches the note as H. This holds while the note's window is Vignette's key window, or the list of targets opened
  from it is up, and a modifier of the chord has been down since the chord began. And this hold has placed or opened
  a pin, or pressed on the field: until then a key pressed over an older note is a shortcut's.
- One of the two modifiers let go changes nothing, since a letter typed before the other comes up would be
  a shortcut, and ⌃H deletes.
- The note ends this before it gives the keys back (`onKeysLeaving`), as Return does, so the next
  letter reaches the app in front unchanged. Anything else that takes the keys is seen before the next wait of the main run loop.
  A key pressed before then, as while the main thread hangs, still loses the chord's modifiers.
- The tap leaves every key alone from the event that says both modifiers are up, or once the keyboard has read as
  let go for a second with no such event. The main thread then turns it off. When macOS turns it off, keys that wait go
  back to the app in front. It is then not made again until the chord is pressed again, and neither is one whose
  hold Esc cancelled. When macOS refuses or ends it, a key ends the hold, as it does with no note.
- `FieldKeys` decides for each key, as a pure value (`LiveKeyTapTests`). It leaves alone a key with none of
  the chord's modifiers, and a key with another modifier that is not Shift, which is a shortcut. Esc keeps the
  chord while its hotkey is held with it (`docs/live-ink-esc.md`), and loses a Shift that joined.
- The letter is the one the keyboard layout in use gives with no modifier. The tap sets no text on the
  event: the app that gets a key works its letter out from the key code, the modifiers and the layout.
  The unit test covers five keys in the layout in use on the Mac that runs it. Dead keys and input methods
  are not tested.
- A key that waited or lost the chord's modifiers does not end the chord. The tap notes when it went down, and
  `ModifierChord` counts only keys after that (`lastFieldKey`). Shift may join the chord meanwhile, for a
  capital. Any other modifier still ends it.
- An `@` lists the sessions with the chord held too, and the hold goes on. The letters, the arrows and Return reach the list as
  they reach the field. A press on a row picks it, and one anywhere else on the list does nothing; neither places a pin
  (`LiveNotePopover.pressList`). With a chord that has Shift in it, or a layout whose `@` needs ⌥, no `@` can be typed until
  both keys are up.
- A key typed in the field, or text composed there, ends listening for the rest of the hold, unless a pin is placed or opened after it, or an `@`
  picks a session and leaves the field without words. The next hold listens again, and fills a comment left without words (`docs/live-ink-note.md`).
- Down opens the list of targets, which needs the pointer, so it ends the hold as a shortcut's key does
  (`ModifierChord.cutShort`).
- With ⌃⇧ or ⌥⇧ no capital can be typed until both are up, since Shift is taken off. With ⌃⌘ or ⌥⌘, ⌘Return
  is Return and ⌘V is V until both are up, and so is a ⌘V another program posts then. With the others, a
  shortcut that adds ⌘, such as ⌘V, needs the chord up.
- `[state] liveInk.keyTap` is whether the note takes keys typed under the chord. The log says `[live-ink] key tap on`
  and `off`, with why. It also says how many key events waited, down and up each counting one, and whether the note took
  them, they went back to the app in front, or Esc dropped them.
