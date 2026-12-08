# A pin gel's spring and live ink's clock (2026-12-08)

A hover card's spring and a new pin's bloom ticked on display links of their own. Live ink's clock
(`InkClock`) also draws the pins' gel, on its own beat and whenever the pointer moves. When the clock
drew a gel in the refresh where a spring step then moved it, the screen could show the gel's old
picture at its new place, for one to four frames. Both springs now tick on the clock
(`Tween.Ticks.inkClock`), which runs them at the start of each refresh, before it draws any gel.

## What the VM QA run found

The VM QA run of main 5a95447d found three faults that looked like a gel showing a picture drawn for
another frame:

- Add Pin's teardrop was drawn squashed for 3 frames.
- A leaving hover card's rim was doubled at the screen's edge.
- A leaving card in the middle of the screen showed a square corner behind its rounded one.

## Ruling out a dropped draw

`PinGel` now logs a draw that gets no drawable or no command buffer: one `[gel]` line a second at
most, naming the layer and its frame. QA checks 8 and 9 ran again in `vignette-e2e` on the M2
(run `2026-12-08-171225`), with the M2's load between 28 and 80. No run logged a `[gel]` line.

The doubled rim came back in `c8-edge2.mov` at frame 273 (60 frames a second). In the frames on
either side of it, the rim and the card's glass line up. In frame 273 the glass's left edge has
moved 14 pt right with the card, and its right edge has stayed put. The rim keeps its old size but
sits 14 pt right and 2 pt down, at the card's new corner. Its right side stands 14 pt past the
glass. The rim shows its old picture at its view's new place. Its gel layer kept one size, 320 by
128 pt, so nothing was stretched.

## The test that told the causes apart

Two causes were left. The VM might show a drawable a frame after the transaction it was presented
with. Or the clock might draw the rim in the same refresh as the leave's first step, before the
step, because the card's spring ticked on its own display link. After the first step, `clockHold`
keeps the clock off the rim for the rest of the leave.

A scenario rested on the edge pin until its card grew, then left, nine times in one recording. A
script found the rim's rightmost strongly blue pixel in each frame and counted the frames where it
stood past the card's edge. Both builds ran twice in one boot, in the order A, B, B, A. A leave counts when the recording holds
at least one frame of the card moving as it leaves:

| Build | Leaves | Leaves with the rim past the card |
|---|---|---|
| A: the card's spring on its own display link | 12 | 6 (one lasting 4 frames) |
| B: the card's spring on the clock | 8 | 0 |

If the spring made no difference and leaves were independent, all six faults would land in build A
with a chance of about 2.4% (one-sided Fisher exact test). Counting only leaves whose step frames
were all recorded, it is 4 of 9 against 0 of 5, about 13%. With 0 of 8, build B could still fault
on up to 31% of leaves (one-sided 95% bound). A late present in the VM that did not depend on when
the spring ticks would have struck either build, and would not have held one picture for four
frames. The spring moved to the clock for the reason the zoom's springs did: a step that moves a
gel comes before the clock draws it (`docs/zoom-start-gap-2026-12-07.md`).

## The bloom

A bloom step redraws the teardrops' gel in the transaction that grows the face (`EditorPins.bloomed`),
and the clock draws the same layer. The same order can show the old drawable in a frame that has grown
a 32 pt step (`PinGel.frameStep`), and a drawable of the old size is stretched to fill it. That
would draw the squashed pin the QA run saw. Its springs moved to the clock with the card's. This
run did not measure the bloom.

## Limits

- The load on the M2 was between 28 and 80 throughout, as it was for the QA run. A busy main thread
  makes more refreshes where the clock and a spring both run, so the fault was likely more frequent
  here than on a quiet Mac.
- Every check ran in the VM. A check on a Mac's own display is still to do.
- The recordings dropped frames, more in build B, which lost one leave entirely. A one-frame fault
  there could go unrecorded. The script counts only a rim standing more than 5 pt right of the card.
- The leaves sit in four runs at different loads, so they are not fully independent.
- `PinGel.draw` also returns nil without logging when it cannot make its textures or vertices, or
  when `InkGel.encode` fails after taking a drawable.
