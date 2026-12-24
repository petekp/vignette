# The late frame in each peel

On the person's Mac 19 of 20 peels logged `late=1`, with a gap of 16.7 to 33.3 ms, and each had a
`[main] slow inventory` line of 12 to 15 ms. This note says what the late frame was, what changed, and what
the start of a peel is made of. `docs/rules/peel.md` has the rules that came of it.

## How it was measured

A Release build of the unit tests on a MacBook Pro with an M2 Pro. Its screen was locked, so a timer drove
the sheets at 120 steps a second in place of the display. A late step therefore shows a busy main thread, not
a frame the display missed. The folder had 1,063 stored drawings, 234 requests and 174 replies.

## The cause

A delete moves the file to the Trash, the watcher lists the folder again, and the listing is handled on the
main thread while the sheet is in the air. That took 11.9 to 16.4 ms. The sweep of the drawings took 7.1 to
7.7 ms of it, the requests 1.6 to 5.5 ms and the removal about 2 ms. All 6 deletes with that work had a gap of 12.7
to 19.3 ms around it. Of 6 without it, 1 had a gap, of 13.2 ms.

The time went into comparing strings. The names and paths came from Foundation as `NSString`, and each
comparison called back into it.

## The change

The watcher's queue makes the names and keys native Swift strings, and the sweep looks for the name in the
listing first. The sweep now takes 0.6 to 0.8 ms, the requests 0.7 to 0.8 ms, and all of `listed` 1.3 to 1.6 ms.
The order and the rule for deleting a drawing did not change.

Two other ways were weighed. Comparing on the watcher's queue needs a copy of the drawings that can be out of
date by the time its answer arrives, and what it says is gone is then deleted. Holding the work until no
sheet is in the air moves the same stall to the closing column or the next key. Cheap comparisons need neither, and
every other animation gains too.

After the change, 1 of 36 single deletes had a late step, of 13.5 ms. It came with the first listing
that had a change, where the requests took 4.8 ms because the test had just made their folders.
Several deletes in quick succession had 5 late steps in 9 runs, of 12.5 to 17.0 ms, and Undo 1 in 11 runs, before
anything moved. The last run, with every change below, had none in 12 single deletes, 3 quick runs and 3 Undos. What is left there is SwiftUI's layout of the column and Core Animation's commits, 4 to 6 ms a
pass and up to 10 ms just after the key.

## The start

From the key to the first moving frame took about 22 ms here, down from about 33. The sheets are made off the
main thread, then drawn flat over the card, then the display must show them, and then they move at the next
refresh. The last two are waits for the display. They stay: without them the card would vanish before its sheet is there.
On a real display each wait is up to a refresh longer.

## The cards that close the gap

- The spring that closes a gap ran on a number from 1 to 0, and SwiftUI ended it with about 2% left. After three
  deletes the cards jumped the last 6 to 7 points in one frame. What is left now counts a thousand
  times heavier, so the spring runs until nothing visible is left.
- The column's top fade moved with the column's height, ahead of the cards, and cut about a fifth off the top
  card while the gap closed. It now stays at the panel's edge.
- Each card passing under a still pointer took the hover, with its dim, its buttons and its drag image. Now only
  the card that will land there does.

## Still open

No frame of this has been measured on an unlocked 120 Hz display. The `[peel]` line on the person's Mac says
when each late frame came.
