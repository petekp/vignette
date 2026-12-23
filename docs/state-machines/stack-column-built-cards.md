# The corner and the stack: the built cards, lift and carried cards

This file continues [The corner and the stack: the long column, older shots and pictures](stack-column.md), which has the column's introduction. Its rules are in `docs/rules/stack-column.md`.

### CardColumn built cards (implicit)

Owner: `CardColumn` in `StackView.swift`, with `StackModel.keptBuilt` (`StackModel.swift`) and `StackLayout.slots(meeting:visible:sizes:lifts:)` (`StackLayout+Slots.swift`). Tests: `ColumnSlotsTests`, which covers which cards meet a band and nothing of the view's building.

The column builds a card's view only while its slot is within one viewport of the view (`StackLayout.reach`, `StackLayout+Slots.swift`). Every other card is an empty frame of its drawn size in the `VStack`, so each card sits where a column of built cards would put it.

**States**, per card: built or an empty slot. The inputs are `scroll`, `liftLeft` and `widthScale`, which `CardColumn` reads as its animatable data (`CardColumn.swift`), so SwiftUI hands it each frame's value while they spring, and `keptBuilt`. The selection strip's lift follows the first selected card's (`stripLift`, `StackView.swift`).

**Transitions**

| State | Event | Next state | Effects |
|---|---|---|---|
| slot | a frame where the card's slot, drawn its lift below, meets the band `scroll - reach … scroll + viewport + reach` | built | `CardView` made in the slot with `.transition(.identity)`, drawn its lift times `liftLeft` below the slot |
| slot | the card enters `keptBuilt` | built | the same |
| built | a frame where the slot is outside the band and the card is not in `keptBuilt` | slot | `CardView` removed with no transition, so a fade is not still running if a fling brings it back |
| built | the card leaves `keptBuilt` while outside the band | slot | the same |

`keptBuilt` holds the cards in the annotator or in a stitch (`outCards`, `forming`), those a removal carries (`carried`), the pressed, dragged, hovered, focused and entering card, the card that carries a drag-select's gesture (`sweepCard`), and every card showing a notice (`StackModel.swift`).

**Invariants**

- Every slot has its card's drawn size whether the card is built or not, so `StackLayout.cardFrame` holds for each card. Checked by: nothing.
- A card meets the band by where it is drawn, its lift included. Checked by: `ColumnSlotsTests.testALiftedCardMeetsTheBandWhereItIsDrawn`, `testTheCardsMeetingABandAreEveryCardWithAnyPartInIt`, `testABandInTheGapBetweenTwoCardsMeetsNeither`, `testABandPastEitherEndMeetsOnlyTheCardsThere`.
- A card whose view holds state that would end with it (a press, a drag, a hover, a notice's overlay, a drag-select's gesture) stays built. Checked by: nothing; `keptBuilt` lists them.
- A relayout the column cannot read, a removal's, must not leave a card unbuilt on its way through the view. Held by `carried`, below.

**Late and concurrent answers**

- A frame reads `scroll`, `liftLeft` and `widthScale` as drawn then, so a spring that carries the column far builds the cards on its way. A removal's relayout is a layout animation the column cannot read; `carried` covers it.

### StackModel.liftLeft (implicit)

Owner: `StackModel.addLifts` and `liftLeft` (`StackModel.swift`), `LiftParts` (`StackSlots.swift`), `ThumbnailController.lift(from:over:)` and `springLifts` (`ThumbnailController+Lifts.swift`), read in `CardColumn` (`CardColumn.swift`). Tests: none.

A change that moves cards to new slots lifts each back to where it was drawn and springs the lifts to 0: a capture, a column shown over another, a gap closing or opening. A lift has four parts, one a change, and every card shares what is left of each part, so a card the column builds in mid-spring is drawn where the others are.

**States**: `liftLeft` (four values, 1 to 0), `lift` (four distances a card), `drawnLiftLeft` (`liftLeft` as last drawn), `liftDuration`.

**Transitions**

| State | Event | Next state | Effects |
|---|---|---|---|
| any | `addLifts(lifts)`, some card moved | the next part of `lift` = `lifts`; that part of `liftLeft` = 1 | set with animations off |
| any | `addLifts` with no lifts | — | — |
| a part at 1 | the next turn (`springLifts`), or the next refresh (`closeGaps`, `reopen`) | `liftLeft` springs to 0 | the sheets in the air follow their slots (`followSlots`) |
| springing | `addLifts` again | another part = 1 | the parts before run out under it |

**Invariants**

- A card is drawn the sum of its parts, each times what is left of it, below its slot, so a change in the middle of another moves no card at once. Checked by: nothing.
- `lift` is not cleared when a spring ends: `liftLeft` at 0 is what stops it drawing. Checked by: nothing.
- A fifth change within one spring takes over the oldest part, whose rest is dropped. Checked by: nothing.

### StackModel.carried (implicit)

Owner: `StackModel.carried` (`StackModel.swift`), set by `ThumbnailController.removeCards(where:)` (`ThumbnailController+Scroll.swift`). Tests: none.

Takes cards out of the visible column and keeps built every card whose slot passes through the view while the relayout runs. A removal's relayout is a layout animation, which `CardColumn` cannot read frame by frame, and the cards above the removed ones slide down by their height, which can be more than the margin the column builds past the view.

**States**: `carried` (a set of card ids), a timer set with each removal (`2 × ui.relayoutDuration`).

**Transitions**

| State | Event | Next state | Effects |
|---|---|---|---|
| any | `removeCards(where:)` | `carried` = the cards that stay and whose slots meet the band from `scroll - reach` to the built range's top plus the height that leaves (`fall`) | `model.removeCards` runs (the focus moves to the newest card if its card left), then `keepPictures`; a timer starts |
| `carried` set | the timer fires, `carried` equals the set it set | `carried = []` | — |
| `carried` set | the timer fires, `carried` differs | — | a later removal's timer clears it |

`StackModel.removeCards` has callers that do not carry, and `takeOutOfPanel` (`ThumbnailController.swift`) removes cards with `model.cards.removeAll`: the slide-out's `removeCards { _ in true }` (`ThumbnailController.swift`), `present` (`ThumbnailController.swift`) and `removeOverflow`.

**Invariants**

- A card in `carried` is built (`keptBuilt` includes it) until the timer clears it. `carried` and `sweepCard` are not `@Published` (`StackModel.swift`), so clearing them redraws nothing: the card stays built until the next published change. Checked by: nothing.
- The timer compares the set, not the removal. A second removal that carries the same cards is cleared by the first's timer, up to `2 × ui.relayoutDuration` before its own. Checked by: nothing; not run.

**Late and concurrent answers**

- A timer that fires with a different `carried` leaves it, so a removal in the middle of another keeps the newer set built.
