# What a delete costs while its picture peels

A deleted card's picture peels off the stack (`docs/rules/peel.md`). This note has what the main
thread spends on it, beside the app before the peel (commit 67188199, whose cards close the gap at
once). The mark was that no single piece of main-thread work takes 4 ms, so two pieces fit in one
frame at 120 Hz. **The peel misses it.** On average it is still two to
four times lighter than what it replaces, and about a third lighter for the first delete.

## How it was measured

A Release build of the unit tests on a MacBook Pro 14-inch with an M2 Pro, with 30 cards in the stack.
The screen was locked, so nothing was presented and no frame could be late. The Mac was also running
other work. Each figure is the longest single stretch of main-thread work in one run, in ms. The app
before the peel ran twice and the peel three times.

| Case | Before the peel | With the peel |
|---|---|---|
| First delete after launch | 13.3, 22.7 | 11.0, 10.5, 14.7 |
| First Undo | 25.8, 25.8 | 5.8, 7.9, 8.3 |
| One delete later | 9.7, 9.5 | 4.1, 4.4, 4.7 |
| Delete six | 13.2, 14.6 | 4.9, 7.4, 5.5 |
| Undo six | 35.4, 41.0 | 7.2, 9.0, 11.8 |
| Three deletes in a row | 24.5, 30.0 | 4.3, 4.9, 9.5 |
| Undo while a sheet is in the air | 25.9, 32.4 | 6.6, 7.1, 11.2 |

A processor that has been idle runs this work about three times slower. With its clock kept up, one
run of the peel gave 4.0, 2.5, 6.5, 7.2, 4.2, 9.9 and 6.2 ms in the same order.

Most of the long pieces come before anything moves, where they are a slower start and not a stutter.
The 9.5 ms and 9.9 ms ones do not: they came as the gaps closed after three deletes.

One sheet took the GPU at most 1.57 ms a frame and six took 3.18 ms.

## What is still open

No frame has been measured on an unlocked display. The peel is right when an unlocked 120 Hz display
shows no late frame in a Release build, from a sheet's first moving frame until the last card rests.
A late frame there means moving the sheets' clock off the main thread, for example with
`CAMetalDisplayLink`, and not trimming SwiftUI's share further.

One property of the path shows in its test: as the last corner lets go, the corners change speed in
one step, because the line the sheet bends along stops moving. Their positions do not jump.
