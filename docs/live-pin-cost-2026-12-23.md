# What a live pin costs to draw

A live pin's teardrop is the editor's pin gel, one `EditorPins` for each pin, and its area's outline is
drawn flat by Core Animation. This note has the measurements behind both choices.

## How it was measured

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

## What was chosen

The budget was 4 ms, half of a 120 Hz frame. Outlines in gel went over it with one `EditorPins` each. One for the
overlay is far inside it, but its texture covers every pin on the overlay, so two pins in opposite
corners of a large display would take hundreds of megabytes. One pin could also not fade or leave alone.

A flat outline takes no surface of its own. With it the median of ten pins is inside the budget, and
the slowest frames in a hundred are up to 1.7 ms over it. A gel outline is 4.5 pt wide and mostly one colour:
the flat one leaves out its glint, its glow over dark content and its light from the pointer. Four
strips would keep those, at four surfaces for each area, which ten areas could not afford.
