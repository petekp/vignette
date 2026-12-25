# A deleted card's sheet

The rules are in [docs/rules/peel.md](../rules/peel.md). Terms are in [Vignette's state machines](../state-machines.md).

### StackGap (implicit)

Owner: `StackModel.gaps` (`StackSlots.swift`), `ThumbnailController+Peel.swift`. Tests: `PeelStackTests`.

A deleted card's place in the drawn column. It is not in `cards`, so no key or action reaches it.

| State | Event | Next state | Effects |
|---|---|---|---|
| card in `cards` | a Delete, card in view (`peel`) | gap, not covered | card leaves `cards`, the slot still draws it, its sheet is made |
| card in `cards` | a Delete with it, card out of view or its sheet on the way back | gap, covered | the slot draws nothing |
| not covered | the display has shown the sheet and its turn has come (`covered`), the sheet could not be made, or, with no sheets (`peelsRun`), its fade ended | covered | marks let go |
| all covered, no sheet holds a slot | `letGo`, or an Undo turned the last stuck sheet round | no gaps (`closeGaps`) | the others lift and spring into place, or the stack closes with no card left |
| any | Undo (`reopen`, `fillGaps`) | card in `cards` under the gap's id | an uncovered one draws on, a covered one is in `forming` until `landed` |
| any | the stack closes or shows a new column, or the screens change | no gaps (`dropGaps`) | — |

**Invariants**

- No gap is left once nothing is in the air. Checked by: `PeelStackTests`, at rest after each case.
- A gap keeps its place among the cards as others come and go (`older`, `newer`). Checked by: nothing.

### PeelSheets.Sheet (explicit)

Owner: `PeelSheets` (`PeelSheets.swift`), driven by `PeelStage` (`PeelStage.swift`). Tests: `PeelMotionTests`.

**States**: `phase` (`covering`, `moving`, `landing`, `landed`), and in `run` which way it moves (`leaving` or `returning`). Before a sheet exists its picture is being made (`PeelMaterials`), and `cancel` ends that.

| State | Event | Next state | Effects |
|---|---|---|---|
| none | its picture is made | `covering` | drawn flat over the card, with its controls |
| `covering` | on screen, and its turn (`begin`, `leave`) | `moving`, leaving | the slot stops drawing the card |
| `covering` | Undo (`comeBack`) | none | the card was never taken off the screen |
| leaving, some of it stuck | the last corner lets go | leaving, loose | `letGo` when no other holds a slot |
| leaving | past the screen's edge | none | `gone` |
| leaving | Undo | returning, from its place and speed | the slot opens if it had closed |
| none | Undo after it has gone (`comeIn`) | returning, from past the edge | — |
| returning | deleted again, or the stack closes (`leaveAgain`) | leaving, from its place and speed | — |
| returning | flat on its slot | `landing` | a change waits for the next frame |
| `landing` | that frame is handed over (`land`) | `landed` | the slot draws the card again |
| `landing` | deleted again, or the stack closes (`leaveAgain`) | leaving, from flat | the change that waited does nothing |
| `landed` | three frames after that card was handed over | none | `gone` |
| returning or `landing` | the annotator opens the card (`giveUp`) | none | the card's image comes from past the edge |
| any | `drop` | none, or loose ones go on with `keepsLoose` | — |

**Invariants**

- A sheet deleted earlier is drawn over a later one. Checked by: `PeelMotionTests.testASheetDeletedFirstLiesOverALaterOne`.
- The sheet's place has no jump at any turn. Checked by: `PeelMotionTests`, for an Undo and a second delete at any moment.
- The display links run only while a sheet is up, one is being made, or a piece of work waits for a refresh (`isRunning`). Checked by: `PeelStackTests`, at rest.

**Late and concurrent answers**

- A sheet made after its card came back is not laid down: `cancel` removed its request. Each delete's covering sheets wait for the display on their own (`PeelCover`), so a later delete does not hold them back. A covering sheet that the display never reports is taken as shown after three refreshes from its drawing, or 30 from when it was laid down.
- A frame still being drawn when the last sheet goes is not shown (`PeelPlayer.stop`), and the layer is hidden at once, whatever work still waits for a refresh. What the stack was to do with that frame is still done.
- `PeelPlayer` can draw a refresh before `PeelSheets.step` hears of it. A leaving sheet that has ended by then is left out, and a returning one lies flat (`PeelSheets.shown`, `look`).
