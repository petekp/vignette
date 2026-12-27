# Undo and Redo in the stack and the annotator

- Cmd+Z undoes what Vignette last did to a screenshot, and Shift+Cmd+Z redoes it, as Finder's Undo
  does. One timeline holds every step in the order it was made (`UndoTimeline`): Delete, Stitch,
  opening a screenshot in the annotator and closing it, and
  between those the editor's own steps on the screenshot open then. Delete and Stitch make a step whatever asked for them: the stack's
  hand, or a `vignette://trash` or `vignette://stitch` from a script. Undoing Delete puts each file
  back from the Trash with its drawing, its message and its history, which the Trash does not keep, and its card back where it
  was in the column, as its picture comes back in and lies down there (`docs/rules/peel.md`). Its agent, its title and its Sent tab are extended attributes, so they travel
  with the file. A send still in its grace when the file went stays cancelled, and an agent reply's
  record stays marked removed. Undoing Stitch moves the stitched file to the Trash and brings back
  the cards it took out of the column; redoing it puts the file back and takes them out again.
- Copy, Copy Without Drawing, Copy Paths, Open, a selection, a scroll, a dismissal and a drag out
  change no file the stack owns, so they make no step, and Don't send is already the undo of a
  send. Don't send on a live ink note does make one when its comments have no window to go back to, since
  the note's file goes to the Trash then (`docs/live-ink-sent-pins.md`). No stack action renames a file. A rename in Finder is Finder's to undo, and the steps follow
  it to the new name.
- A step acts on the file it was recorded for, and never on another that has taken a name it had. So a
  step holds the file (`UndoTimeline.TrackedFile`), whose name a rename changes, and never a name to look
  up later. The timeline hears of renames only. When another app deletes a file and a
  new one takes its name, only opening it again, redoing its Delete and undoing its Stitch tell the two apart (`FileIdentity`).
- `validateMenuItem`
  on the stack's panel and on the editor names the step ("Undo Move to Trash", "Undo Close
  Drawing", "Undo Arrow"). Vignette is an accessory app and its Edit menu never shows. The names
  reach a person through VoiceOver, which hears them after each Undo and Redo, and a script through
  `[state] stack.undoTitle` and `redoTitle`. `docs/voice.md` has the names.
- Cmd+Z reaches Vignette only while the stack or the editor has the keys. Lone thumbnails never take
  them, and the app in front keeps its own Cmd+Z. Deleting the last card closes the stack, so its
  step waits for the stack's next opening.

## Opening and closing a screenshot

- Opening a screenshot in the annotator is an "Open Drawing" step, and the run ending with it
  closed is a "Close Drawing" step (ADR 0029). Moving from one screenshot to another without the
  annotator closing is one "Open Drawing" step, which undoing takes back to the screenshot before:
  Left and Right, a click on another card, a queue moving on to its next file.
- Every opening is a step, whatever asked for it: a card's Draw, a click, a queued
  `annotate` of several files, which makes one step per file, or `vignette://annotate` from a
  script. Redo opens the screenshots again one at a time. It does not start the queue again.
- While a screenshot is in the editor, Cmd+Z undoes the editor's steps made since this opening
  began (`docs/editor-undo.md`). The next Cmd+Z undoes the opening: the annotator closes and the
  stack shows again, and the one after goes on to the steps before it. Shift+Cmd+Z walks forward the
  same way, through the opening, then the editor's steps redone, then the close. With nothing older left
  in the timeline, as after a relaunch, the screenshot's stored steps are undone before its opening.
  Over lone thumbnails nothing would have the keys once the annotator closed, so there Cmd+Z stops
  at the opening's start and beeps.
- The steps of an earlier opening of the same screenshot wait at their place, after the close before
  them is undone.
- Undoing a close opens the screenshot again as it was closed, with its history. A close that came
  from Done, Send or Reply is undone the same way: the screenshot opens again, and nothing is
  uncopied or unsent. Redoing a close closes it as Esc does, with
  no copy and no send.
- Undoing an opening leaves the editor's steps that were undone in it on the screenshot's redo.
  Redoing the opening opens it where it began, and Shift+Cmd+Z then redoes those steps. A new step in
  the editor ends what the timeline could redo, as a new step ends the editor's own redo.
- A screenshot opened or closed by Undo or Redo moves on the flights a click on its card or Esc
  starts. The stack keeps the keys while the card flies home (`AnnotationRun.Event.undo`), so the
  app in front never gets a Cmd+Z meant for Vignette.
- A step whose file has moved since (the Trash was emptied, a new file took the name, the stitched
  file is gone or replaced, the screenshot to open again or to delete again was deleted or replaced) is used up with a beep, as a disabled menu item's shortcut beeps. It also logs an
  `[undo] can't …` line, since its card is not on screen to say so. A step that can run in part
  does that part and logs the rest.
- A card that a Stitch's Undo or Redo brings back joins the open stack as a new card does
  (`ThumbnailController.putBack`, through `shiftUp`). A deleted card comes back as
  `docs/rules/peel.md` says. One card that comes back takes the focus. Several,
  or one while cards are selected, become the selection, as Finder selects what its Undo put back.

## While the files move

- Files go to the Trash and come back off the main thread, one at a time and in the order asked for
  (`FolderWrites.Moves`), since a move can take seconds in a folder a sync service keeps. A Delete's
  cards leave at once. Its step takes its place in the timeline at once too, so the Edit menu names
  it and two quick Deletes undo in the right order.
- A file that could not go stays in the folder with its drawing,
  and its card comes back: to its place in the open stack, or to the corner when the stack has closed
  since (`ThumbnailController.bringBack`). Two such cards wait for the stack's next opening: one Finder
  renamed just before its move failed, and a lone thumbnail open in the annotator that a script trashed.
- A Cmd+Z or Shift+Cmd+Z whose step waits for files, or that follows a key that does, waits its turn
  (`UndoTimeline.waiting`).
- A key waits 2 seconds at most (`UndoTimeline.patience`), and then it and the keys behind it are
  dropped with one beep, so a stalled folder never answers with a burst of steps nobody expects. An Undo or a Redo whose own
  files take longer is set aside (`late`) and ends when they have moved.
- An Undo of a Delete whose files have not come back when Vignette quits leaves them in the Trash. The
  next launch's sweep removes the drawings `Drawings.restore` wrote for them.
- Nothing makes a card for a file on its way to the Trash (`ThumbnailController.makeCard`), a command
  that names it answers `missing-file`, and an agent's marks do not join its drawing. No file Vignette
  writes takes the name of one that is moving (`FolderWrites.isTaken`).
