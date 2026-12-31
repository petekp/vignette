# Live ink: a sent note's pins on its card

The rules are in `docs/live-ink-sent-pins.md`.

### SentPins, the pins on a card (explicit)

Owner: `SentPins.swift` (`Phase`), held by the card's file in `StackModel.sentPins` and driven by `ThumbnailController+SentPins.swift`. Tests: none.

**States**: `working`, `queued`, `waiting`, `ended`, `folding(from:)`, none. Beside the phase, `landsAt`: set until the flight is over. The flight places the card's copy until then, and nil lets the card rest it.

**Transitions**

| State | Event | Next state | Effects |
|---|---|---|---|
| none | `carry`: the note was sent | `working` | `landsAt` is set when they fly |
| `working` | `sentPins(queued: true)`: the client answered that the session holds the comment | `queued` | the light fades out |
| `queued` | `sentPins(queued: false)`: its turn started | `working` | the light fades in |
| `working` | `sentPins(wait: true)` | `waiting` | the thinking light fades out |
| `waiting` | `sentPins(wait: false)` | `working` | the light fades in |
| any but `folding` | `foldSentPins` | `folding` | they move to the card that reports the result; `endFold` is set |
| `working`, `queued`, `waiting` | `endSentPins`, the card in the column or open in the annotator once it has said so | `ended` | the light fades out; a card that comes back to say so has the pins, unlit |
| any | `endSentPins`, still no card once it has said so | none | — |
| `ended` | `dropEndedPins`: the card leaves the corner, flies away from the annotator or closes with it | none | — |
| `folding`, `landsAt` set | `sentPinsLanded` after the fold was to begin | `folding` from now | `endFold` is set again |
| `folding` | `endFold`'s time is up | none | — |
| any | `dropSentPins`: Don't send, a quiet Done out of sight, the card that reports is another and this one was deleted, or another note's pins fold on the card | none | — |

**Invariants**

- A fold ends on time whether or not anything draws it. Checked by: `endFold`, a timer that asks no view.
- The card holds its place only while `isFolding`, so pins cannot keep it up. Checked by: `leaveCorner` reads the clock.
- A card's pins are drawn once, but for a hand-over. Checked by: `landsAt` keeps the card's copy all but clear until the flight gives it the pins (`SentPinsTrip.isOnCard`), and `CopyCrossing` gives the two copies strengths that look like one.

**Late and concurrent answers**

- `endFold`'s timer for a fold that was moved to a later start: the phase it was set for differs, so it does nothing.
- A turn that ends while the pins are in the air: `folding` waits for `landsAt`.
- An entry whose card was deleted while the session works stays until the turn ends, then goes. An Undo of the delete finds it.
- An entry whose card left the corner while the session works folds on the card that reports.
- A reply held back for a turn that then ended keeps the pins until it is presented. When a clear cancels it first, `replyCancelled` ends them.

### SentPinsTrip, the flight (explicit)

Owner: `SentPinsTrip.swift` (`Phase`), one per request in `SentPinsTrips`. Tests: `SentPinsFlightTests` covers the way there, `NoteCardTakenBackTests` a comment taken back, refused or quit on before it is stored.

**States**: `ready`, `out`, `landed`, `back`, `fading(from:then:)`, `over`. Beside the phase, `released`: the send can no longer be taken back, `turnsBackOnceReady`: it was taken back before the pins could leave, `isOnCard`: the card draws the pins or is taking them over, `since`: when the person sent the comment, nil while they still write it, `mayLeaveSince`: since when the comment is on disk, and `crossing` (`SentPinsCrossing`): the steps of the `CopyCrossing` that the card's copy and the panels' have taken, nil when only the panels draw the pins.

**Transitions**

| State | Event | Next state | Effects |
|---|---|---|---|
| none | the field is open on unsent pins (`LiveInk.standBy`) | `ready`, `since` nil | the copies are drawn, all but clear, and once they were shown the clock stops |
| `ready`, `since` nil | the person's pins change | `ready` | the copies are drawn again |
| `ready`, `since` nil | the field closes with nothing sent | `over` | the copies go |
| `ready`, `since` nil | `change`: the comment was sent | `ready`, `since` set | the clock runs |
| `ready`, not taken back | the comment is on disk, the copies were shown and the card has a place | `out` | the copies show, then the windows' pins go |
| `ready`, not taken back | no place after `longestWait` | `landed` | the windows' pins fade |
| `ready` | `takeOff` at motion 0 | `landed` | the windows' pins fade out as the card's fade in |
| `out`, `isOnCard` false | the last pin touches a card that stands still | unchanged | pushes of the column wait (`SentPinsHold`), 0.5 s at most |
| `out`, `isOnCard` false | the card stands still, the pins all but do, and the card's window has room for them | `out`, `isOnCard` true | the two copies cross, a step a refresh or two while a push waits, and then the panels stop |
| `out`, the copies crossing | the card is over 0.75 pt from where the crossing began | `out` | the card's copy takes the last step at once, and the panels' a refresh later |
| `out` | the copies have crossed, and the display has had 0.05 s to drop the panels' | unchanged | a push that waits goes |
| `out` | motion set to 0 | `fading`, then `landed` | — |
| `out` | the flight is over, the copies have crossed, and the display has had 0.05 s to drop the panels' | `landed` | the card's pins show at rest |
| `out` | the card has no place, shows its controls near the end, or is not drawn or does not stand still for `longestAstir` | `fading`, then `landed` | — |
| `ready`, the copies not shown yet | `turnBack` | `ready` | `turnsBackOnceReady`: `turnBack` runs again once both are done |
| `ready`, `out`, `landed`, `fading` | `turnBack` | `back` | the panels draw the pins, and a refresh later the card stops; `LiveInk.putBack`, held back on the windows |
| any but `over` | `turnBack` that cannot fly: motion 0, screens that changed, a card out of sight, or from `ready` no pin in sight | `over` | `putBack`, shown at once |
| `back` | the pins are home and their drawings on the windows were shown | `over` | the windows' pins show, then the copies go; before the main run loop next waits, the field opens (`openFieldOnPutBack`) |
| `back` | a window is out of sight | `fading`, then `over` | `showPutBack` |
| `landed` | `release`, or landing once `released` | `over` | the panels close |

**Invariants**

- Every frame shows each pin. Meant by `CopyCrossing` on the way to the card, by the card's copy staying a refresh longer in `turnBack`, and by the order of the two commits in `leaveWindows`, `land` and `flyBack`; only a film can check it.
- Once the copies have crossed, the pins and the card move as one. Checked by: they are layers of one window, in the card's own view.
- No frame shows a pin twice in two places. Meant by `canCross`, `SentPinsHold` and the crossing's cut when the card moves; only a film can check it.
- The flight's light is lit only while the pins' phase is `working` and they are on their way out. Checked by: `SentPinsTrip.light` asks `sentPinsAreLit` on each refresh.
- The note's file is deleted only when every comment on its card is back on a window. Checked by: `SentPinsTrips.turnBack` compares the card's pins with those it puts back.
- Until `over`, the trip can be turned back. Checked by: `release` ends it only from `landed`.
- The ask's marks leave once. Checked by: `LiveInk.flying` keeps them out of `finish`'s timer, and `finished` runs from the take-off.
