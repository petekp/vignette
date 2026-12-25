# The long column

The rest of the stack's rules are in `docs/rules/stack.md`.

- The recent stack reaches back past its first `recentCount` cards, to the oldest file in the
  folder. A scroll toward older cards that brings the view within 1.5 viewports of the column's top
  asks for the next `recentCount` screenshots older than the oldest card (`OlderShots`,
  `ThumbnailController+Older.swift`). The main thread never lists the folder:
  `ScreenshotWatcher.older(after:top:shown:limit:)` reads the order on a background queue.
- Only the stack the shortcut opened loads older cards; the corner's own cards made into the
  stack by a selection are the latest captures and nothing more. A column longer than
  100 cards and `recentCount` lets pictures go far from the view (`CardPictures`, `docs/rules/memory.md`).
- The column builds a card only while its slot is within one viewport of the view (`CardColumn`,
  `StackLayout.slots(meeting:visible:sizes:lifts:)`). Every other card keeps its slot in
  the `VStack` as an empty frame of its size, as a deleted card's gap does once its sheet covers it, so each card sits where a column of built cards puts
  it and `StackLayout.cardFrame` holds for every card, built or not. `CardColumn`, `StackModel.keptBuilt` and
  `ThumbnailController.removeCards(where:)` say which other cards stay built, and why.
