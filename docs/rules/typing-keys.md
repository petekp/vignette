# Keeping the keys while the person types

- While the person types in the annotator, an app that comes forward by itself does not get the keys. An agent
  that runs `open` on a page is the common case. The page waits behind and every letter lands in the field. This holds
  for the message, a pin's comment and a text mark. The title is a label nobody types in.
- macOS does not say who brought an app forward. `TypingHold`, a pure value, reads it from what came just
  before. The person's own signs are a press of the mouse, Command, Control, Option or Globe held or let go, a
  change of Space, and the keys going to a panel such as Spotlight's. A sign stands until the field gets a key
  after it and `signLasts` has passed. A press outside Vignette comes from `OutsideClick`'s monitor, at once, and from the
  time macOS gives for the last press, which macOS 27.3 updates only twice a second, for one the monitor does not hear.
  After a very short press the app can come forward before the press is heard. It is refused then, and let in as the
  press arrives, when the pressed window is its own (`TypingKeeper.pressedOutside`).
  Add a case to `TypingHoldTests` before changing what counts.
- With no sign, the field keeps the keys while it holds words and got a key since the annotator opened, however long the
  person pauses. An empty field keeps them for `typingLasts` after a key. When neither holds, the app gets them.
  An `@` search in the session control holds a word from its `@` on (`ToolbarPanel.holdsWords`).
- Only an ordinary app is refused, one with a Dock icon. Spotlight, launchers, password prompts and macOS's permission
  dialogs always get the keys, and so does any app while a menu is open.
- Never fight an app. One that comes again after `comingLasts` with nothing typed between gets the keys, since the person may have
  asked for it by voice or with a launcher's key, which leave no sign. So does one refused `refusals` times within
  `refusalsCount`, or one that activates more than `activations` times in one coming. Each logs one `[focus]` line.
- `TypingKeeper` takes the keys back in `didActivateApplication`'s own turn. It activates Vignette first: on macOS 27.2.1 a
  panel that only made itself key lost the keys again 6 ms later. It then checks that the field has them. After
  `backWithin` without them it gives up, says so in the log, and the letters held go to the app in front.
- The end of typing in the message field (its caret, its `@` list, its undo step) waits for that answer:
  `ToolbarPanel.onTypingEnded` runs once the keys are lost for good, never from `didResignKey` itself. A
  window with a field that should keep the keys conforms to `TypingWindow`.
- With Accessibility, `TypingKeyTap` holds the letters typed in the gap. It reads which process macOS sends each key to
  and holds only one bound for another app while the field may keep the keys. The field then takes them in order. The
  tap runs on its own thread, from the first key typed in a field until the field loses the keys, and sends held keys on after
  `limit` whatever the main thread does. Without Accessibility, or while a password field has the keys (macOS shows no
  tap those), the letters typed in the gap go to the other app.
- `FocusReturn.previousApp` stays the app the person was in: an app that came forward with no sign of theirs is not
  remembered. If it is still in front when the annotator closes, the person is in it, and `FocusReturn.annotatorCloses`
  remembers it.
- A held letter reaches the field through `NSWindow.takeKey`, so `NSApp.currentEvent` is another event meanwhile. Code in a
  field that reads a key's modifiers asks `NSWindow.keyHandedOn` first.
- `[focus] the message kept the keys: <app> came forward by itself` is logged once per refusal, and
  `[focus] the message lost the keys to <who>` whenever a field that was typed in loses them, to a window of Vignette's too.
