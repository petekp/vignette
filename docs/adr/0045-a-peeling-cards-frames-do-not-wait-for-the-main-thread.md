# A peeling card's frames do not wait for the main thread

Status: accepted, 2026-12-24.

A deleted card's picture peels off the stack as a sheet that Metal draws. A display link on the main thread
worked out each frame, so any work there that ran past a refresh made the sheet late. On the person's Mac every
delete had one or two late frames, 16.7 ms apart where 8.3 ms was due.

## What runs where

- `PeelPlayer` draws the sheets. A display link on a thread of its own (`LinkThread`) asks for a frame at each
  refresh, and the frame is made on `PeelRenderer.frames`.
- It draws from a `PeelScene`: a copy of the sheets, their pictures and meshes, and the column's fade.
  Everything about a sheet is read from the time a frame will be on screen, so the copy stays right until
  something changes.
- The main thread gives it a new scene at each change: a delete, an Undo, a scroll, a slot that moves. It keeps
  its own display link for what the stack does: covering a card, landing, and letting go of a slot.
- A frame that must reach the screen together with a change of the stack goes back to the main thread.
  `PeelSurface.show` presents it and changes the stack in one Core Animation transaction. So does a frame for
  which the layer has to move.
- No other frame is drawn until that transaction has been sent, or it would reach the screen first. Core
  Animation sends it as the main run loop goes to sleep, and `PeelSurface` waits for that.

So the sheets wait for the main thread only where the stack changes with one of them: as it covers its card, as
it starts to move, as it lands, and when the layer has to grow. All sheets wait then, since they share one
layer. Main-thread work at that moment still makes a frame late.

## What was weighed

- Only making the main thread's work shorter. That was done too, for the requests
  (`docs/peel-late-frame-2026-12-23.md`). Alone it leaves the sheet at the mercy of the next thing to run there.
- Core Animation playing the sheet. It has no curl that bends along a path, and an Undo has to turn the sheet
  round from its exact place and speed.
- `CAMetalDisplayLink`. It hands out the drawable itself. The frames that go back to the main thread need a
  drawable from the same layer, presented with a transaction, so there would be two sources for one layer.
- Sending the main thread's transaction at once with `CATransaction.flush`. It also sends whatever another part
  of the app has changed so far in that turn, and the annotator's close relies on two changes going together
  (`WindowRemoval`).

## What it costs

A refresh that finds the layer's drawings all under way is drawn once the display has shown one, so it can reach
the screen up to two refreshes after its time. The `[peel]` line gives that as `behind-ms`. No display has
measured it yet.

Two display links run while a sheet is in the air. A change of course reaches the sheet at the next frame that
has not been drawn yet. The cards that close the gap are still drawn by SwiftUI on the main thread.
