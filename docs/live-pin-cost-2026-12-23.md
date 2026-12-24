# What a live pin costs to draw

A live pin is the editor's pin gel, one `EditorPins` for each pin, with its area's outline in gel too. The
gel is drawn in pieces: only the band along each edge is drawn, and no field is stored. This note has what
that saves, how it was measured, and what a display still has to show. `docs/live-ink-pins.md` and
`docs/rules/pin-gel.md` say how it works.

## What it takes, before and after

"Before" is the gel the editor uses: one Metal layer as large as the pin and its area, with a stored field. Both were
measured in one run on the M2, by the method below, at a load of 7 to 10. The time is the main thread's, median and
99th percentile, for a frame in which every gel is drawn. The memory is Metal's count while the gels are drawn.

| Case | Memory before | Memory after | At rest after | Time before | Time after |
|---|---|---|---|---|---|
| Ten areas of 230 x 300 pt | 71.7 MB | 15.3 MB | 7.7 MB | 6.37, 7.65 ms | 5.12, 6.63 ms |
| Ten points | 6.1 MB | 1.9 MB | 0.9 MB | 3.53, 4.36 ms | 2.17, 2.91 ms |
| One area of 1500 x 1000 pt | 103.2 MB | 6.0 MB | 3.0 MB | 0.90, 1.71 ms | 0.84, 1.58 ms |
| Two areas side by side, 5K | 14.5 MB | 3.1 MB | 1.5 MB | 1.74, 2.39 ms | 1.55, 2.09 ms |
| Two areas in opposite corners, 5K | 15.8 MB | 3.1 MB | 1.5 MB | 1.63, 2.25 ms | 1.47, 2.21 ms |

| A drag out to 1500 x 1000 pt, 120 steps, three rounds | Before | After |
|---|---|---|
| 99th percentile of a step | 14.3, 14.6 and 15.3 ms | 4.6, 3.7 and 3.6 ms |
| Steps that made a new picture | 71 | 6 |
| Memory at its end | 102.7 MB | 6.4 MB |

The process's footprint is given as its rise over the empty window. In four rounds, ten areas took 122 to 131 MB
before and 30 MB after, and the large area 117 MB before and 17.7 MB after. About 12 to 15 MB of each
"after" figure is there for two pins as for ten, and only while gels are being drawn. At rest the large area
took 3.0 MB, and ten areas 7.7 MB in three rounds of four and 14.9 MB in one.

## Against the targets

| Target | Result |
|---|---|
| Ten areas, at most 20 MB | Missed while the gels are drawn, by the method's rule that the largest count decides: the footprint is 30 MB. Metal's count and the pictures' own bytes are 15.3 MB. At rest every count is under it. |
| Ten areas, at most 4 ms at the 99th percentile | Missed on the M2 under load: 6.63 ms here, and 5.50 to 7.92 ms in three earlier runs. Met once, at 2.85 ms, in a run in which the old gel took 3.41 ms. |
| One large area, at most 12 MB | Missed while it is drawn, by the same rule: the footprint is 17.7 MB. Metal's count is 6.0 MB. At rest both are 3.0 MB. |
| A drag to it, at most 4 ms a step, with no new picture at each step | Met in two rounds of three. The first round had 4.58 ms. Six steps of 120 make a picture. |
| Two corners of a 5K display cost no more than side by side | Met, 3.1 MB each. |
| The picture is the same as the old gel's | Met but for ties, below. |

The M2 changes its speed with its load, so ten areas took 2.2 ms in one run and 5.1 ms in another. At the
median the new gel was 11 to 21% faster than the old one in five runs. What is left of a frame of ten areas
is thirty sheets, three for each pin, each with its own render pass and its own picture to hand to Core
Animation. One sheet shared by every pin on a display would cut that to about two thirds. That is an
estimate, not a measurement. It was not built: a pin could then not leave or fade without the others being
drawn, and its sheet would have to be packed again as pins come and go.

## What each idea gave

- One command buffer and one transaction for every gel in a tick took ten areas from 6.37 to 5.21 ms, median. It is in
  `InkClock`, so the editor's shipped pins have it too.
- Working the rounded box's field out in the shader, with no stored field, took ten areas from 72 MB to about half.
- Drawing only the band along the edge took the rest. It is what makes a large area as cheap as a small one.
- Letting a sheet's second picture go 1 s after the last draw halves the memory at rest.
- Giving a dragged area room for the whole display's length at once took a drag from new pictures on every step to
  6 steps of 120.
- Two pictures in Metal's own layer, in place of three, saved nothing that Metal's count shows.

Pins in the editor still draw through one Metal layer. Pieces are a parameter of `PinGel` and `EditorPins`,
so the editor could take them. That is a change to a shipped surface, and was not made.

## The picture

The new shader draws the old gel's two passes to the same bytes: none of 10,633,490 lit pixels differ, and
none of 71,868 in live ink's line. Pieces against the old gel, at every size, pointer place and time in the
test:

| Shape | Largest difference, of 255 | Pixels over 4 | The old gel against itself, moved 0.001 pt |
|---|---|---|---|
| Along a drag | 2 | 0 | not measured |
| Teardrop | 3 | 0 | 4, 0 pixels |
| Outline with handles | 5 | 2 | 98, 15 pixels |
| Outline | 80 | 12 | 241, 25 pixels |
| Outline and teardrop | 25 | 21 | 25, 25 pixels |
| Two outlines crossing | 76 | 12 | 196, 41 pixels |

The few large differences are ties: a pixel exactly between two rods, or on the edge of the glint, that
rounding sends one way or the other. The old gel does the same when it is moved by a thousandth of a point,
at more pixels.

Core Animation's composite of the pieces, over light, dark and mixed content, has no seam: on the pixel
grid, half a pixel off, 0.13 pt off, scaled 1.37 and at half opacity. Its largest difference is 43, at three
pixels, the same ties.

## What a display still has to show

- Whether a picture ever tears.
- Whether the window server holds a picture back. A sheet then makes a third, and ten areas with three pictures each take 22.5
  to 23.4 MB until the pins rest. One run under load did this with no display.
- What the window server takes for the layers.

# The first measurement, which chose a flat outline

This part is what was measured before the gel was made light. The flat outline it led to was turned down, and is gone.

A temporary unit test on the M2 (M2 Pro, macOS 27.2.1) put ten pins on a `LiveMarksLayer` of 1512 x 982 pt
at 2x, in a window that was never shown. It then did what `InkClock.tick` does for a frame in which every
gel is drawn, as when the pointer moves: encode, commit, wait until scheduled, present, flush the
transaction. Each row below is 580 frames at 60 a second, after 20 left out. The app's code was compiled with
`-O`. Other work was running, at a load of about 5 for the first four rows and about 8 for the last. The
display's own compositing is not in the numbers, so a real frame costs more than these.

| Ten pins, main thread | Median | 99th percentile | Worst | Memory |
|---|---|---|---|---|
| Points, one `EditorPins` each | 3.28 ms | 4.00 ms | 4.59 ms | 6 MB |
| Points, one `EditorPins` for the overlay | 0.88 ms | 1.14 ms | 1.40 ms | 39 MB |
| Areas of 230 x 300 pt, outlines in gel, one each | 5.82 ms | 6.59 ms | 8.02 ms | 72 MB |
| Areas, outlines in gel, one for the overlay | 1.23 ms | 1.91 ms | 3.28 ms | 108 MB |
| Areas, outlines flat, one each | 3.74 ms | 4.71 ms | 5.19 ms | 6 MB |

The run at the higher load measured ten points, one each, at 3.84, 5.70 and 16.11 ms.

One command buffer for all ten, in place of one each, took ten points to 2.87, 3.46 and 4.25 ms. It
changes how the clock draws every gel, the editor's too, so it was not kept.

| One area of 1500 x 1000 pt | Memory | A step of a drag out to that size, median | 99th percentile |
|---|---|---|---|
| Outline in gel | 103 MB | 4.01 ms | 13.45 ms |
| Outline in gel, in four strips | 22 MB | not measured | not measured |
| Outline flat | 2 MB | 2.09 ms | 4.06 ms |

The memory is what Metal reports as allocated. A flat outline is drawn by the window server, and what it
takes there was not measured.

# Making the gel light: the method

A person asked for the gel to stay round an area, so its cost has to come down. This part was written
before anything was measured.

## The cases

Each case is measured for today's gel, the control, and for each change, in one run of one temporary unit
test on the M2. The control and the changed gel take turns, so other work on the Mac falls on both.

- Ten areas of 230 x 300 pt, one `EditorPins` each, laid out as in the first part.
- Ten points, one `EditorPins` each.
- One area of 1500 x 1000 pt, at one size, and dragged out to that size in 120 steps.
- Two areas of 230 x 300 pt side by side, and the same two in opposite corners of a 5K display
  (2560 x 1440 pt at 2x).

## What is measured

- Main thread time. One frame does what `InkClock.tick` does when every gel is drawn: encode, commit, wait
  until scheduled, present, flush the transaction. A case is 580 frames at 60 a second, after 20 left out.
  A drag is its 120 steps, each one `show` and a flush. The result is the 99th percentile over a case's
  frames, by nearest rank.
- Memory, as the rise over the empty window, three ways: what Metal reports (`currentAllocatedSize`), the
  process's footprint (`phys_footprint`), and the bytes of every picture the gel holds, added up from their
  sizes. An IOSurface may be missing from Metal's number. The largest of the three counts.
- New textures made at each step of a drag.
- The picture. The changed gel and the control draw the same shapes at the same time and pointer, over
  light, dark and mixed content, at rest, with the pointer near, and at sizes along a drag. Each pixel of
  the gel's own picture is compared, and then of Core Animation's composite of it (`CARenderer`). The
  result is the largest difference in any channel, of 255, and how many pixels differ. A seam would show
  in the composite, also with the layers half a pixel off the display's grid.

## What passes

| Case | Memory | Main thread, 99th percentile |
|---|---|---|
| Ten areas of 230 x 300 pt | at most 20 MB | at most 4 ms |
| One area of 1500 x 1000 pt | at most 12 MB | at most 4 ms a step of the drag, with no new texture at each step |

Two areas in opposite corners of a 5K display take no more than two side by side. The picture is the same
as today's.

## What this cannot show

The window is never shown, so the window server takes nothing and holds no picture back. A gel that keeps
two pictures here may keep a third on a display, so the memory with a third is worked out too. Whether a
picture tears needs a display.
