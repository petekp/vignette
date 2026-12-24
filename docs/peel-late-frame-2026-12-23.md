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

## What was still late, and what changed on 2026-12-24

On the person's Mac each of four deletes still had one or two late frames, of 16.7 ms. They came about 28 ms
after the folder's report of the deleted file, or as the other cards started to close the gap. Both are moments
when the main thread works, and the main thread drew the sheets.

The measurements are from the same MacBook Pro with its screen locked, now with 850 drawings, 252 requests and
174 replies. 202 of the requests were cleared, 147 of them more than a week ago. Each run had 40 single deletes,
each with a real report of its file. A late step is a gap over 12.5 ms, and the two versions are not timed the
same way. Before, it is between two ticks of the main thread's timer. After, it is between two frames being
taken up for drawing, away from the main thread. Neither says that a display showed the frame.

| Run | The report, median and worst | Deletes with a late step | Longest gap |
|---|---|---|---|
| Before | 5.1 and 6.7 ms | 8 of 40 | 17.1 ms |
| Before, main thread held in each peel | 5.2 and 5.5 ms | 40 of 40 | 44.7 ms |
| After, first run | 1.9 and 2.1 ms | 0 of 40 | 10.0 ms |
| After, second run | 1.6 and 2.0 ms | 0 of 40 | 10.0 ms |
| After, third run | 1.5 and 1.8 ms | 0 of 40 | 11.1 ms |
| After, fourth run | 1.5 and 1.6 ms | 0 of 40 | 11.4 ms |
| After, fifth run | 1.5 and 1.6 ms | 0 of 40 | 10.0 ms |
| After, main thread held in each peel | 1.6 and 2.1 ms | 0 of 40 | 12.3 ms |
| After, main thread held, second run | 1.6 and 2.0 ms | 0 of 40 | 12.3 ms |

The held runs show the change: the main thread is held for 30 to 40 ms about 190 ms into each peel, and the
sheets no longer stop. The hold never fell while a sheet covered its card, started or landed, where a frame
still waits for the main thread. 8 against 0 without the hold is weaker, because the timer's own unevenness
counts against the old code. The runs were made one after another, not in turn, and the old code ran an earlier
copy of the test. Six runs of quick deletes and eight Undos of the new code had no late step.

The mark set before the runs for the report was 1.5 ms at the median and 3 ms at worst. The worst met it in
every run after. The median met it in three of the seven and missed it by up to 0.4 ms in the others.

- Most of the report's time was `ScreenshotRequests.prune`. For each request cleared over a week ago it went
  through every reply, and built a file address for each before it looked for the name in the listing. It now
  sorts the replies by request once and looks for the name first. Which folders it removes did not change.
- The sheets are drawn without the main thread
  (`docs/adr/0045-a-peeling-cards-frames-do-not-wait-for-the-main-thread.md`).
- A refresh that found all three of the layer's drawings under way was given up. In the one late delete that was
  traced, the display reported two of them within 0.1 ms after that. The refresh is now drawn as soon as one is
  reported. Without this, 4 of 80 deletes in the two runs that were kept had a late step. With it, 0 of 200 did,
  which still allows for up to 1.5% of deletes.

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

## The late frames of the cards that close the gap

SwiftUI draws those cards on the main thread. The person's log has five late frames of theirs in four deletes.
The gap starts to close 280 to 320 ms after the sheet's first moving frame, since peels differ a little in
length. The table reads the closing spring, of 0.22 s, at each one's time.

| Late frame | Its gap | After the close began | Left of the way |
|---|---|---|---|
| 22:42:00.301 | 12.6 ms | about 23 ms | 67 to 100% |
| 22:41:58.701 | 13.5 ms | about 190 ms | 1.7 to 4.6% |
| 22:41:58.978 | 16.0 ms | about 467 ms | under 0.01% |
| 22:41:59.109 | 12.8 ms | about 598 ms | under 0.001% |
| 22:42:00.911 | 15.0 ms | about 633 ms | under 0.001% |

In the last three the cards had about a hundredth of a point or less to go, for a gap 200 points high. Nobody
can see those. SwiftUI runs the spring on until nothing visible is left, and the `[peel]` line counts all of it.

On the MacBook Pro, 20 deletes in a column of 60 cards and 20 in one of 6 had no turn of the main thread over 3
ms in the 1.2 s after the close began. A turn that drew the column took 0.55 ms at the median and 2.4 ms at
worst with 60 cards. Each of two such runs had one gap over 12.5 ms, of 12.5 and 12.6 ms, 13 ms into a close.
That is the wait `closeGaps` makes on purpose: it lifts the cards in one refresh and starts the spring in the
next, and the count takes the cards as moving from the lift. The person's first late frame came at the same
point, so it may be that wait too, with nothing moving yet. The second, of 13.5 ms, came while the cards moved,
and the test does not reproduce it. SwiftUI drew the column every 3.3 ms here, not at a display's pace, so the
gaps between its frames do not carry over. A locked screen leaves out what a real display adds: Core Animation's
commits to the window server at its refreshes, and the hover. `docs/column-close-plan-2026-12-24.md` is the plan
for a close that does not need the main thread.

## Still open

No frame of this has been measured on an unlocked 120 Hz display. The `[peel]` line on the person's Mac says
when each late frame came.
