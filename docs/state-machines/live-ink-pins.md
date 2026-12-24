# Live ink: the person's pins

A press on the live screen places a numbered pin, and the comment field moves between the pins until they
are sent. The rules are in `docs/live-ink-pins.md`. The chord and the inking lifecycle that let a press
reach this machine are in [live-ink-inking](live-ink-inking.md), and what becomes of a sent pin's ask in
[live-ink-asks](live-ink-asks.md).

### LivePinPress (explicit)

Owner: `LivePinPress.swift`, held as `LiveInk.press` and driven by `LiveInk+Pins.swift` (`pressed`, `dragged`, `released`, `cancelPress`). Tests: `LivePinsTests`.

One press of the pointer while inking.

**States**: none (`LiveInk.press` nil), click (`isDrag` false), drag (`isDrag` true, with `area`).

**Transitions**

| State | Event | Next state | Effects |
|---|---|---|---|
| none | press on the comment field | none | the field takes the keys; `holdUsesNote` |
| none | press on a reply | none | nothing |
| none | any other press | click | `prepareResponder`; `turnedAt` set |
| click, drag | a press, as the release before never came | click | `released()` for the old press first |
| click | a move past `dragDistance` | drag | the area is drawn on the screens' surfaces, above every window |
| drag | a move | drag | the area is drawn again on the screens it is on |
| click | release | none | opens an unsent pin, picks an answer's mark, or places a point pin (`hit`) |
| drag | release | none | places an area pin, or a point pin when it is under `smallestRectangle` |
| click, drag | Esc, `stopInking` | none | `cancelPress`: the area goes, and no pin is placed |

**Invariants**

- A press is never both a click and an area: `isDrag` does not go back to false. Checked by: `LivePinsTests`.
- A press cut short places nothing. Checked by: `cancelPress`, nothing tests it.

**Late and concurrent answers**

- A release after the chord came up: `releaseWatch` is set, so `pointerActed(.released)` also ends the inking.
- A release the tap never saw: the 50 ms `watchRelease` ends the press once the chord is up, and the next press ends it while the chord is held ([hand-3](plausible-findings-requests-to-live-ink.md#hand-3)).

### LivePins (explicit)

Owner: `LivePins.swift`, held as `LiveInk.pins` and driven by `LiveInk+Pins.swift`, `LiveInk+Note.swift` and `LiveInk+Listening.swift`. Tests: `LivePinsTests`.

A pure value: the pins no ask has taken, the ones an ask took that are still on the screen, and the one the field is on.

**States**: `unsent` (each with `number`, `words`, `typed`, `taken`), `sent`, `open` (an unsent pin's id, or nil), `lastNumber`. Of one pin: unsent without words, unsent with words, sent, gone.

**Transitions**

| State | Event | Next state | Effects |
|---|---|---|---|
| gone | `place` | unsent without words, open | the next number; `taken` is the answer's mark a click picked |
| gone, 99 pins up | `place` | unchanged | `placePin` beeps before it gets here |
| unsent | `open(id)` | open | the pin it leaves keeps its words, or stays without any |
| unsent | `write`, `type` | with or without words | `type` also marks the words the person's, which speech no longer replaces |
| open, with words | `pressReturn`, another pin has none | the other pin open | `.open` |
| open, with words | `pressReturn`, no pin is without words | all sent, none open | `.send(ids)` |
| open, without words | `pressReturn` | gone; the first without words, else the newest, open | `.open`, or `.close` with none left |
| unsent | `pressCommandReturn`, some pin has words | those with words sent, the rest gone | `.send(ids)` |
| open | `closeField` | with words: unsent, not open. Without: gone | `taken` comes back |
| unsent | `discardUnsent` | gone | `taken` comes back |
| unsent, sent | `left`: it was cleared or finished, or its window closed and it is not in `staying(of:)` (unsent with words, or open) | gone | the field goes to the newest left, or closes; `taken` leaves its answer for good |
| sent | `giveBack`: its ask was stopped | unsent with its words, the newest open | `takeBackPins` |
| sent | `giveBack`: its ask failed | unsent with its words, `open` unchanged | `takeBackPins` |

Pins out of sight (`waitingPins`: on a minimized window or another Space) are passed over by `pressReturn`, `pressCommandReturn`, `discardUnsent`, `button` and `isAllSaid`.

**Invariants**

- `open` is nil or an unsent pin. Checked by: `open(_:)` and `go(to:)`; `LivePinsTests`.
- A number is used again only once `unsent` and `sent` are both empty. Checked by: `nextNumber`; `LivePinsTests`.
- An empty pin is never sent. Checked by: `pressReturn`, `pressCommandReturn`; `LivePinsTests`.
- Every pin in `unsent` or `sent` has its mark on a surface or a window. Checked by: `remove` and `windowClosed` both reach `pinsLeft`; nothing tests it.
- A pin's words are on its mark only once it is sent. Checked by: `stamp`.

**Late and concurrent answers**

- Words heard after the field moved: `SpokenTurns` gives each word to the pin the field was on when the word began. A turn starts at the press that placed or opened its pin, so words said before the field got there move to the new pin (`heard` in `showWords`).
- Esc after a pin is placed over a menu, before its field opens: `dropWaitingPin` takes that pin off, and a field up on another pin stays.
- An answer that ended while a pin held its mark: `drop` puts the mark back only while `asks.isAnswer` still holds.
- Return while the field has not moved to the newest pin yet, as a menu closes: `pressReturn` does nothing (`notePlace?.anchor == open`).
