# Checking a live ink change

These are the checks for a change to live ink. Its rules are in `docs/live-ink.md`.

- `Tests/LiveInkTests.swift` holds the unit tests: the chord, strokes, placement and result cards.
  `Tests/LiveInkHoldTests.swift` holds when pending ink joins its note, goes back, and how its fill is timed.
  `Tests/NoteCardWaitTests.swift` holds how a note card's wait ends, in any order of reply, turn end and delivery.
  `Tests/NoteCardGroups*.swift` hold how the notes one turn end answers end together.
  `Tests/LiveAsksTests.swift` holds the asks' sequences: asks waiting their turn, answers on the screen together, late
  callbacks, erasing, follow-ups, dismiss, finish and clear, and random sequences that check the invariants.
- `Tests/LiveKeyTapTests.swift` holds what becomes of each key typed with the chord held. The tap itself needs
  posted or real keys: `scripts/input.swift` posts a held chord from a process trusted for Accessibility.
- A script reaches the note with no hand on the keys: `live-ink-chord-down`, `live-ink-stroke` per
  stroke, then `live-ink-chord-up` (all need `debug`). A VM's VNC cannot press ⌃⌥, so a VM check
  opens the note only this way. Set `ui.liveInkHoldSeconds` to 0, as `scripts/e2e/live_ink.py` does,
  or wait it out after the last stroke: `live-ink-chord-up` takes back ink that has not joined its
  note. The state's `liveInk.held` counts the ink still waiting.

