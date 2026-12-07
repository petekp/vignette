# Pins jittering while the editor zooms, 2026-12-06

An area pin's outline and teardrop jumped against the picture while the editor zoomed. Two callers drew
the pin gel's Metal layer. `PinGel.show` drew new shapes at once, in the transaction that moves the
picture. Live ink's clock (`InkClock`) also drew the same layer from its own display link, to light it
from the pointer and keep its material drifting. With both drawing during a zoom, the screen often showed
the outline from another step than the picture's. It was up to 61 px off, and an offset held for up
to about half a second. Keeping the clock off the layer while `show` draws removes the offsets. The recordings do not
show which drawing was lost or out of order, only that the two drawing together caused it.

The fix keeps the clock from drawing a `PinGel` for `PinGel.clockHold` (0.3 s) after `show` drew it.
During a zoom or a drag, `show` draws every step itself, with the pointer's place and the material's
time, so the gel stays lit and drifting while the clock waits. Once the shapes hold still, the clock
draws it again. The hold is a time window, not a single presenter. The first step after 0.3 s of
stillness can still meet a clock drawing in the same frame. The 16 zoom starts recorded after the fix
showed no offset.

## How it was measured

The end-to-end test copy ran in the `vignette-e2e` VM on another Mac. A driver script opened a
1600 × 1000 test picture with a red square 14 px outside each corner of an area. It drew an area pin over
that area, then recorded the screen while it zoomed in and out. It used a pinch, a trackpad Cmd-scroll,
Cmd-wheel notches and Cmd+Plus, each with the popover open and then closed. The pinch and scroll were
posted as gesture and scroll events with their phases. The recordings are 2048 × 1536, twice the
screen's points. They hold a frame each time the screen changed, at up to 60 a second.

A frame reader found the picture's scale and place from the four red squares. It then found each outline
edge from its blue pixels within 64 px of where the picture puts it. A frame counts when all four squares
are found and agree on the scale within 2 %, which means the area is on screen. Past about 4× the area
leaves the screen, so the fastest part of a deep zoom goes unmeasured on both sides. A frame is off when
an edge is more than 3 px (1.5 pt) from its place, or is not found within 64 px. A run of off frames
lasts until the next frame in the recording.

| Take | Before: frames off | Before: worst | Before: longest run | After: frames off | After: worst |
|---|---|---|---|---|---|
| Pinch, popover open | 35 of 127 | 57 px | 1050 ms | 0 of 179 | 0 |
| Pinch, popover closed | 32 of 238 | 47 px | 467 ms | 0 of 269 | 0 |
| Trackpad Cmd-scroll, open | 22 of 99 | over 64 px | 283 ms | 0 of 86 | 0 |
| Trackpad Cmd-scroll, closed | 0 of 89 | 0 | | 1 of 206 | 3.4 px |
| Cmd-wheel, open | 41 of 296 | 47 px | 267 ms | 0 of 222 | 0 |
| Cmd-wheel, closed | 0 of 257 | 0 | | 0 of 289 | 0 |
| Cmd+Plus, open | not recorded | | | 0 of 255 | 0 |
| Cmd+Plus, closed | 14 of 161 | 58 px | 183 ms | 0 of 308 | 0 |

The before run was at `ea8daacc`, the commit before the fix. A second run there, with logging, showed
offsets in 4 of its 5 takes, up to 61 px. The 1050 ms run starts with an outline 3.7 px off, held while
the screen was still, and runs on into a 57 px jump. The two takes with no offsets before carry no evidence either way. The inputs were
the same in both runs, but the zoom levels reached differ between runs, by up to 1.7 times. There is one
recording per take and state.

With the popover open, it often covers part of one red square. That moves the square's centre a little,
but after the fix 326 frames with a partly covered square show no offset at the 3 px threshold.

A one-frame lag would show as an offset that grows with the outline's motion between frames. After the
fix, the edges moved a median 4 to 21 px between changed frames, and the offset's slope against that
motion is within ±0.002 in every take. A one-frame lag gives a slope near −1.

In the debug run, `show` got a drawable on all 800 draws, so a missing drawable is ruled out. A run
that held the clock off the pin gel for 0.3 s, before the fix was written, also removed the offsets.
It used the same change as the fix, so it repeats the result rather than adding evidence for a cause.

The teardrop and the popover are measured less well. The reader takes the teardrop's box from blue pixels
right of the outline, which picks up the popover's text caret. In Cmd+Plus with the popover closed, the
teardrop's box shrank by up to 13 px in five frames after the fix, while the outline stayed within 0.6 px.
The enlarged frames show no shift. The popover's top edge stayed within 3 px of its place against the
area in nearly every frame, before and after. Few of those frames are moving ones, so a popover that
lags by a frame is not ruled out.
