# The annotator and its reducer

- The annotator must open instantly, so the editor opens at `prepare`, before the image is
  decoded (`AnnotationController.open`). Opening first is
  what lets the keys work from `prepare`, and it leaves no moment in which an agent's push could
  miss the open drawing.
- Which image is in the annotator, where it came from, what is in flight and what opens next have
  one owner: `AnnotationRun`, a pure reducer held by `ThumbnailController`. The controller sends
  what happened and runs the effects it
  returns. Each image the run sends to the annotator is an `Opening`. Every answer names its opening, and one that names any other than the current one
  changes nothing. The moves into and out of the annotator
  are decided by `AnnotatorTransition`, a pure reducer the run holds privately. A lone thumbnail that closes with nothing to show, no
  copy and no send or failure notice, does not land, whatever else is in the corner. It flies into the corner and
  off the screen's edge (`ThumbnailController.leavesAtOnce`, `flyAway`). A dismissal of the stack takes the image with the column: `hideAnnotator` flies it
  from the editor to its slot's place off the screen, on the slide-out's spring, so a zoomed editor
  springs back to the fit first. The image
  leaves at once, with the newest card, rather than at its slot's place in the stagger. Add a sequence to `AnnotationRunTests`,
  or to `AnnotatorTransitionTests` for the transition's table, before changing either. A swap runs two flights at once, and the
  stack keeps the slot, drawn empty, so the card flies back to the same place. Among lone thumbnails the empty slot
  waits above them all until the picture comes home (`docs/rules/flights-and-presses.md`), and a thumbnail that was alone
  when it opened takes one as the next thumbnail comes up (`ThumbnailController.comeUp`), not on its way home: a slot
  added then made the others jump.
- The flight to the annotator can be interrupted. In `flyingOut` the window has not come up, so
  nobody has seen that image: a `close` or an `annotate` of another key answers in the same turn
  with `abandon` and `returnCard`, and the flight turns around from where it is (`fly` on an id
  already flying keeps the frame and blends the bow). `abandon` is `AnnotationController.abandon()`:
  it parks the drawing and stores it, since the editor holds the keys during the flight and a key
  pressed then can change the drawing.
- Annotating a list is one annotation run with a queue (`AnnotationRun.queue`). Between two files
  the dim stays up and the focus stays with Vignette: `endRun` comes only when nothing follows. The
  run decides nothing about the focus; `CornerPresentation` does, from the ending `endRun` carries.
