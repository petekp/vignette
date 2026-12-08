# The pin outline off at a zoom's start, 2026-12-07

An area pin's outline was often off against the picture in the first 200 ms of a zoom, by up to 59 px.
This happened after the fix in `docs/pin-zoom-jitter-2026-12-06.md`, which keeps live ink's clock
(`InkClock`) from drawing the pin gel for `PinGel.clockHold` (0.3 s) after a zoom's step drew it. A zoom
that starts after 0.3 s of stillness meets a clock that is still drawing the gel. The zoom's spring
(`zoomTween`) ticked from a display link of its own, so its steps and the clock's draws came in no fixed
order.

The fix ticks the zoom's springs, `zoomTween` and `refitTween`, on the clock itself
(`Tween.Ticks.inkClock`). They step at the start of each of its refreshes, before it draws any gel. A
step that moves the picture draws the gel at once, and the clock then leaves it alone. Steps that do not
go through a spring are not covered: a pan, a zoom at motion 0, and a re-fit's jump.

The recordings show that the fix removes the off starts. They do not show how the two draws produced
them. Before the fix, a start where the clock drew in the same refresh, just before the first step, was
off no more often than other starts: 6 of 32 against 5 of 25, and 9 of 60 against 3 of 31 in an earlier
set of runs.

## How it was measured

The end-to-end copy ran in the `vignette-e2e` VM on another Mac, with the driver and frame reader the
2026-12-06 note describes. Each run recorded 8 takes: a pinch, a trackpad Cmd-scroll, Cmd-wheel notches
and Cmd+Plus, each with the popover open and then closed. Each take zoomed in, then out. Runs were made
with the pointer still and with it gliding 3.5 pt a frame. The two builds alternated, in one boot of the
VM. The host's load average was 8 to 47, and some takes did not record: 15 of 48 before the fix and 7 of
48 with it.

The unit is a take. A take counts as off when a frame in the 200 ms after either zoom start has an edge
more than 3 px from its place or missing. The trackpad's zoom out had no frames in that window in any
take, so for that take only the zoom in is measured. The 95 % intervals are Wilson intervals.

| Build | Gliding | Still | Total | 95 % interval |
|---|---|---|---|---|
| Before, at `69710554` | 4 of 16 | 5 of 17 | 9 of 33 (27 %) | 15 % to 44 % |
| Fix | 1 of 21 | 0 of 20 | 1 of 41 (2 %) | 0.4 % to 13 % |

Fisher's exact test gives p = 0.004. Six fix takes had only 1 or 2 frames in the window, against none
before the fix. Leaving out takes with fewer than 3 frames gives 1 of 35 against 9 of 33 (p = 0.006).
Takes in one run share the host's load, so they are not fully independent. Counted by run, 5 of 6 runs
before the fix had an off take, against 1 of 6 with it (p = 0.08). An earlier set of runs at `69710554`
had 11 of 54 takes off. A test build that held the clock off from each zoom input, rather than from each
step, had 1 of 41.

The one take off with the fix was off before its zoom started. After a pinch with the pointer gliding,
the outline rested 3 to 10 px from its place for 0.8 s, and the zoom out began from there. That resting
offset shows in 6 of 12 gliding pinch takes before the fix (4 to 12 px, for 0.8 to 1.3 s) and in 2 of 5
with it. No build showed it in a pinch with the pointer still. It is a separate defect, not yet
investigated.
