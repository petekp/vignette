# Closing the gap without the main thread: a plan

Status: a plan, not started. When a card is deleted, the others close its gap on a spring. SwiftUI works out each frame of that
on the main thread, so whatever else runs there can make one late. This plan moves the motion to Core Animation,
which plays an animation in the window server once it has been handed over.

## Whether to do it

Wait for the person's own log from a build with the change of ADR 0043. In the last log one late frame of five
came while the cards could be seen to move, of 13.5 ms, where 8.3 ms is due and 12.5 ms is the limit
(`docs/peel-late-frame-2026-12-23.md`). Another, of 12.6 ms, came as the close began and may be a wait in which
nothing moves. The folder's report is 3 ms shorter since.

First count only what can be seen: `CardColumn` should report a frame as moving only once the spring has
started, and only while a card has more than half a point to go. Three of the five late frames in that log are
ones nobody could see.

## What would change

Each card's view goes into an AppKit view of its own, `LiftHost`, inside the slot it has today. `CardColumn`
stays a SwiftUI column and lays the cards out in their final slots at once, as it does now. Today it also draws
each card at `lift × liftLeft` below its slot, and SwiftUI changes `liftLeft` in every frame. Instead,
`LiftHost` adds a spring to its layer, from the lift to 0.

- The spring is a `CASpringAnimation(perceptualDuration:bounce:)` on `transform.translation.y`, additive, with
  `ui.peelCloseDuration` and no bounce. Those are the numbers `Anim.spring` gives SwiftUI today, so the motion
  stays the same.
- A second delete during the close adds a second spring. The two add up, as the parts of `LiftParts` do, and no
  card jumps.
- All cards' springs start in the transaction that changes the layout, with one start time.
- The spring's `duration` has to be its settling time. A shorter one would cut off the end of the way.
- With the stack scrolled near its oldest card, `layoutPanel` also springs `model.scroll` to its new limit in
  the same transaction, and SwiftUI draws that. That part has to join the Core Animation spring, or this close
  has to stay on the SwiftUI path. Otherwise a stall pulls the two apart.
- Only the close of a gap moves over at first. A capture, an Undo and a scroll keep the SwiftUI path until this
  one has proved itself.

## What reads the moving column today

| What | Reads | Instead |
|---|---|---|
| `StackModel.drawnLift`, for a card's place and speed. `drawnFrame(of:)` uses it, with six callers: flights that start at a card, a test for a point over a card, and the trash button of a deleted one | `drawnLiftLeft` | one function that gives the spring's place and speed at a time, as `PeelPlace` does |
| `peelCard`, for where a new sheet starts | the card view's own frame, through `convert` | the same function, since a view's frame does not follow its layer's animation. Without this, a delete during a close lays its sheet in the wrong place |
| `CardColumn`, for which cards to build | the lift in each frame | every card whose slot passes through the view, for the whole close, as `carried` does for a removal |
| The selection strip (`DrawnLift`) | `liftLeft` | the same spring on the strip's layer |
| Sheets over moving slots (`followSlots`) | the time | no change |
| The `[peel]` line's column counts | the column's body | nothing: Core Animation does not report its frames, so the check becomes a screen recording |

Pointer events follow a view's place, not its layer's animation. During a close the hover is already held for
the card that will land under the pointer, so a click acts on that card, as now.

## Steps

1. A spike in a test app: 20 hosted cards in a SwiftUI column with its fade mask, closing a gap while the main
   thread is blocked for 30 ms. It passes if a recording on an unlocked 120 Hz display shows a new position in
   every frame. It also answers these open questions: whether SwiftUI's mask holds over hosted views that move,
   whether SwiftUI resets the transform of a layer it hosts, how the scroll's spring joins in, and what 20
   hosting views cost to build and to scroll.
2. `LiftHost` in the column, still with today's motion. A resting card must match pixel for pixel, since a
   peeling sheet and a flight take its place.
3. The close on Core Animation, then deletes in a row, a delete during a close, an Undo during a close, the
   stack closing, and Reduce Motion.
4. The strip. Then remove what only the old close needed.

## What was weighed

- Pictures of the cards that move in place of the cards, as a flight does. The cards would have to change places
  with their pictures twice in each close, and a badge, a notice or a playing hover would stop for that time.
- An AppKit column in place of the SwiftUI one. It gives the same motion, but the entrance, the scroll, the
  narrowing and the strip would all have to be built again.
- Drawing the cards with the sheets in Metal. Every control on a card would need a second drawing.
- Less work on the main thread, and no other change. In the test no turn takes over 3 ms, but that test does not
  reproduce the visible late frame, so what caused it is not known. This does not help when something else in
  the app is busy.

## What it does not fix

The turn that starts the close still runs on the main thread, so the first frame can be late. So can the frame
in which a card is built.
