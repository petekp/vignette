# Checking a live ink change

These are the checks for a change to live ink. Its rules are in `docs/live-ink.md`.

- `Tests/LiveInkTests.swift` holds the unit tests: the chord, placement and result cards.
  `Tests/LiveInkOverlayTests.swift` holds when an overlay takes the pointer.
  `Tests/LivePinsTests.swift` holds what placing, Return, Esc and a stopped ask do to the pins, and when a press is a drag.
  `Tests/LiveVeilTests.swift` holds what the veil leaves clear, that the drawn veil matches it, and which pin and which app lift it.
  `Tests/SpokenTurnsTests.swift` holds which pin each spoken word goes to.
  `Tests/LiveInkListeningTests.swift` holds which comments speech fills, with a stand-in transcriber and no microphone.
  `Tests/LiveInkQuickHoldsTests.swift` holds what each hold's comment gets when the next hold follows at once.
  `Tests/LiveInkReturnForWordsTests.swift` holds how Return waits for words still on their way.
  `Tests/LiveCommentHistoryTests.swift` holds which changes to unsent comments are steps, and
  `Tests/LiveInkUndoTests.swift` what an Undo does to the pins, their marks and the field.
  `Tests/LiveBoxTests.swift` holds where a dragged box goes, whose press it is and how it moves, and
  `Tests/LiveInkBoxTests.swift` a drag in live ink: its words, its steps of Undo, and a window that closed.
  `Tests/LiveInkWaitingTests.swift` holds which comments count as out of sight, how the menu lists them, and when a chosen one opens or says why not. Its window list is a stand-in.
  `Tests/LiveCapturedInkTests.swift` holds which picture stands in after a move.
  `Tests/LivePacketPinsTests.swift` holds how pins are drawn and named in what an ask sends.
  `Tests/SentPinsFlightTests.swift` holds how a sent comment's pin moves on its way, straight or round its card.
  `Tests/NoteCardWaitTests.swift` holds how a note card's wait ends, in any order of reply, turn end and delivery.
  `Tests/NoteCardGroups*.swift` hold how the notes one turn end answers end together.
  `Tests/LiveAsksTests.swift` holds the asks' sequences: asks waiting their turn, answers on the screen together, late
  callbacks, marks that leave, follow-ups, dismiss, finish and clear, and random sequences that check the invariants.
- `Tests/LiveKeyTapTests.swift` holds what becomes of each key typed with the chord held, and of
  those typed before the field has the keys. The tap itself needs
  posted or real keys: `scripts/input.swift` posts a held chord from a process trusted for Accessibility.
- A drag of a box needs posted or real presses, since an event tap takes them. In a VM, `scripts/input.swift` posts them from a process
  trusted for Accessibility, and `[state] liveInk.box` says what is selected, dragged and pointed at.
- A script reaches the note with no hand on the keys: `live-ink-chord-down`, `live-ink-stroke` per
  pin, then `live-ink-chord-up` (all need `debug`). A VM's VNC cannot press ⌃⌥, so a VM check
  opens the note only this way, as `scripts/e2e/live_ink.py` does. The state's `liveInk.pins` lists the
  pins, with which are sent, which are in sight and which one the field is on.

