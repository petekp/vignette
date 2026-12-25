# Decisions: the light on the picture

While an option of a card's question is pointed at in the rail, or staged by a key, the rest of the
picture dims and the option's part stays lit. The rules are in `docs/rules/decisions.md`, under
"The light on the picture".

### DecisionLight (explicit)

Owner: `DecisionLight.swift`, drawn and ticked by `DecisionLightLayer.swift`, driven by
`AnnotationController+Decision.swift`. Tests: `DecisionLightTests`.

A pure value. It holds the part being lit (`aim`), what lit it (`source`), when the dimming clears
after the pointer left the list (`offAt`), and six springs: the opening's x, y, width and height,
the dimming's `strength` and the edge's `danger`. `step(to:)` runs them to a frame's time.

**States**: Off (`source == nil`, `strength` resting at 0), Lit (`source` set, `aim` set), Unlit
option (`source` set, `aim == nil`: an option with no part, the dimming easing out), Leaving
(`offAt` set: the pointer is off the list, the grace running), Fading (`source == nil`, `strength`
above 0 and falling).

**Transitions**

| State | Event | Next state | Effects |
|---|---|---|---|
| any | `show` with a part | Lit | `offAt` cleared; below `unseen` the opening and the edge's colour go straight to the new part, otherwise they spring there from where they are |
| any | `show` with no part | Unlit option | `offAt` cleared; the dimming eases to 0 and the opening stays |
| Lit, Unlit option, by the pointer | `leave` | Leaving | `offAt = now + graceSeconds` (the tweak `decisionLightGrace`) |
| Lit, Unlit option, by a key | `leave` | unchanged | a key's light outlasts the pointer |
| Leaving | `step` past `offAt` | Fading | `source` and `aim` cleared at `offAt` itself, even between frames |
| Leaving | `show` | Lit or Unlit option | the grace is cancelled; the dimming never dipped |
| any | `clear` | Fading | no grace |
| any | `reset` (`DecisionLightLayer.reset`) | Off | at once, no fade |

**What drives it**: `DecisionRailView` reports the option under the pointer through `onPoint`, and
nil only when the row being left is the one pointed at, so the order of two rows' hover events
does not matter. `AnnotationController.point(at:)` turns nil into `leave`. A digit or an arrow that
stages an option shows it `by: .key`. `editor.onPress` clears; `editor.onKey` and typing in the
rail's field clear a key's light; so does the pointer moving more than
`DecisionLightLayer.pointerSlop`, or any drag or scroll, watched by a local event monitor only while a key's light is on.
`openDecision` and `hideWindows` reset it.

**Invariants**

- Between two options that each light a part, `strength` stays 1. Checked by
  `testTheDimmingHoldsFullStrengthFromOneOptionWithAPartToTheNext`, on a scripted pointer path.
- The opening moves visibly only on its springs, never by a jump while `strength` is at or above
  `unseen`. Checked by the same test and `testAnOptionWithNoPartEasesTheDimmingOutAndBack`.
- The layer ticks on `InkClock` only while a spring moves or the grace runs (`isMoving`), and stops
  after. Checked by `testLeavingTheListClearsTheDimmingOnlyAfterTheGrace` for the model; the
  layer's stop is a guard in `DecisionLightLayer.tick`.
- The light is never part of the drawing or of Send: it is a layer on the picture layer, and no
  drawing or rendering reads it. Checked by nothing but review.
