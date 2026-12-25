# Files moving to and from the Trash

Part of the [state machine map](../state-machines.md), which has the terms and how to read a table.

### FolderWrites moves (implicit)

Owner: `FolderWrites+Moves.swift` (`Moves`, `isLeaving`, `isMoving`, `isTaken`, `finishMoves`, `stopMoves`), `FolderWrites+Removals.swift` (`trash`, `putBack`) and `FolderWrites.swift` (`leaving`, `returning`). `UndoTimeline` holds the step each move belongs to ([stack](stack.md)). Tests: `FolderWritesTests+Removals.swift`, `FolderWritesQuitTests`, `FolderWritesPutBackTests`.

Moves files on one serial queue, in the order asked for, while the main thread goes on. What follows a move runs on the main thread in the same order.

**States**: per file, in `leaving`, in `returning`, or in neither. A file asked for twice is in its list twice.

**Transitions**

| State | Event | Next state | Effects |
|---|---|---|---|
| any | `trash` | keys in `leaving` | cards leave, sends in their grace and held comments are cancelled (`cancelHeld`); the moves are queued (`FolderWrites.Moves`) |
| key in `leaving` or `returning` | `removed` | in `deferredRemovals` | —; `listed` passes over it |
| key in `leaving` | its move done, the file went | out of `leaving`, `deferredRemovals` and `pendingPutBacks` | drawings (`.infinity`), `filesRemoved`, the `[trash]` line once for the batch |
| key in `leaving` | its move done, the file stayed | out of `leaving` | the drawing stays, `UndoTimeline` brings the card back; a rescan asked if a removal was held back |
| any | `putBack` | keys in `returning` and `pendingPutBacks` | `UndoTimeline` has written the drawings (`Drawings.restore`); the moves are queued |
| key in `returning` | its move done | out of `returning`, `writtenAt` set if any file of the batch came back; out of `pendingPutBacks` if it failed | `UndoTimeline` settles the drawing and brings back the card; if it failed and another file arrived by its name, that file's card comes up |
| key in `leaving` or `returning` | `stopMoves` at quit, 2 s passed | — | no other move starts; `[trash] error` names the files |

**Invariants**

- A file keeps its drawing and records until it is in the Trash, and its removal is handled once. Checked by: `FolderWritesTests.testAFileOnItsWayToTheTrashKeepsItsDrawingAndIsNeitherListedNorReported`, `testARemovalReportedDuringAMoveThatFailsIsSettledByTheNextListing`, `FolderWritesQuitTests`.
- A file never comes back without its drawing, and the drawing of one that did not come back goes unless it was changed since. `Drawings.sweep` passes over it meanwhile. Checked by: `DrawingsHistoryTests.testADrawingWrittenAheadOfItsFileSurvivesASweepAndGoesOnlyIfTheFileNeverComesAndNobodyChangedIt`, `UndoTimelineTests.testADrawingIsWrittenBeforeItsFileComesBackAndSettledAfter`.
- No file Vignette writes takes the name of one that is moving. Checked by: `FolderWritesTests.testANewFileNeverTakesTheNameOfOneThatIsMoving`.
- No card comes up for a file in `leaving` (`ThumbnailController.makeCard`, `AppDelegate.fileError`). Checked by: the guards alone.

**Late and concurrent answers**

- Another app writes a file by a returning file's name: its arrival is taken for the returning one's, the put-back fails, and the file's card comes up then. Checked by: `FolderWritesTests.testAnotherFileThatTookTheNameOfOneComingBackGetsItsCard`.
- Another app overwrites a leaving file in place before its move starts: its size or date no longer match (`FileIdentity`), so the newer file stays. Checked by: `FolderWritesTests.testADeleteThatWaitedLeavesANewFileThatTookTheNameAlone`, for a new file under the name.
- A newer launch lists the folder while this copy, quitting, still puts a file back: that launch sweeps no drawing until this copy has gone (`Drawings.sweepsFrom`), and takes a file that comes back after its first listing for a new capture. Checked by: nothing.
