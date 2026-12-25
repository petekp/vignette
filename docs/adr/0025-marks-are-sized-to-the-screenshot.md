# Marks are sized to the screenshot

A drawing records a mark scale when it is made: 1 on a capture of the whole screen, less on a
smaller one. The drawing's `pointScale` now means px per drawing point, the screen's backing scale
times the mark scale, and the file adds `markScale`, left out at 1. The format's version stays 1.
Every place that draws a mark already converts through `pointScale` alone, so the editor, cards,
flights, renderings and stitches agree without a change, and an older build that reads a new file
draws its marks at the new size. A note sized for the whole screen covered a fifth of a 300 by
200 pt crop's height with one line. The default of `ui.smallestNoteText`, 16 px, is about what a model sees of a new note on a full capture of a 14-inch MacBook Pro's screen: 34 px text, resized to 15.4 px.

## Considered options

- A separate mark scale beside an unchanged `pointScale`. The sources read `pointScale` in 133
  places across 12 files, and each would need the second number. An older build would draw new
  files at full size.
- A scale worked out from the image each time a mark is drawn. A drawing would change size when it
  reopened on another display or after the rule changed.
- Raising the format's version. An older build would then refuse every new file instead of drawing
  it at the right size.
- A `ui.markScalePower` of 1, where a note covers the same share of every image down to the floor. On a 1512 by 982 pt screen, a new note on a 640 by 400 pt crop then reads at about 9.6 pt in the editor, too small to type in comfortably. The default, 0.5, gives 13.2 pt.

Sources: commit 570360e.
