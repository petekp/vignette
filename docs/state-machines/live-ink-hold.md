# Live ink: the hold before ink joins its note

Ink drawn with the chord held is pending until the pen has been still for `ui.liveInkHoldSeconds`.
Then it joins the note. The rules are in `docs/live-ink-note.md`. The chord and the inking
lifecycle that drive this machine are in [live-ink-inking](live-ink-inking.md).

### LiveInkHold (explicit)

Owner: `LiveInkHold.swift`, driven by `LiveInk+Hold.swift`. Tests: `LiveInkHoldTests`.

A pure value. It records the marks drawn or picked since the chord went down, which of them are
pending, the agent's marks the pending picks took, and when the pending ink joins its note.
`LiveInk` keeps one as `hold`, with the `holdTimer` that runs out at `commitsAt`.

**States**: Empty (`pending` empty, `commitsAt == nil`), Drawing (`pending` not empty, `commitsAt
== nil`: the pen is down, or nothing has lifted since a press), Waiting (`commitsAt` set, the fill
running). `ink` keeps every mark of the hold, pending or joined, for Esc.

**Transitions**

| State | Event | Next state | Effects |
|---|---|---|---|
| any | `startInking` with the chord up before | Empty | a new `LiveInkHold` |
| any | `stroked` while inking (`drew`) | Drawing, or Waiting unchanged | mark pending; a pick also records the agent's mark and its window, and `takeOff` hides that mark without telling the asks |
| Waiting | a press (`strokeMoved` first points, the debug `take`) → `pressed` | Drawing | `holdTimer` stopped; fills fade over `fillTakeBack`, scaled by `fadeScale` |
| Drawing | a lift (`strokeEnded`, the debug `take`) → `lifted(seconds > 0)` | Waiting | `holdTimer` set; `fillHeld` lights each pending mark's gel, one front through them all, newest first (`fillTimes`); even brightening when `motionScale == 0` |
| Drawing | `lifted(seconds == 0)` | Empty | `commitHeldInk` at once |
| Empty | a lift | Empty | nothing |
| Waiting | `holdTimer` fires → `commitHeldInk` | Empty | `asks.reduce(.drew)` per mark; the picked agent marks `remove`d; fills finish and fade; `showNote(takingKeys: false)` while inking, unless a menu is open or a release is awaited |
| Drawing, Waiting | `.interrupted` → `finishInking` | Empty | `commitHeldInk(finishing: fillFinish)`, then the release as before |
| Drawing, Waiting | `stopInking` (release, Esc, cut short, `standAside`, `setOn(false)`) → `takeBackHeldInk` | Empty | pending marks `remove`d; a pick's agent mark put back on its window or surface while `asks.isAnswer` still holds |
| any | `remove` (erase, clear, an ask's end) → `removed` | same, Empty if nothing is left pending | the ids leave `ink`, `pending` and `picked` |

**Invariants**

- Pending ink is never the note's ink: no `.drew` reaches `LiveAsks` until it joins, and `newInk`
  leaves it out. Checked by: `stroked`, `newInk` (`LiveInk.swift`).
- A pick taken back leaves the agent's mark as it was, and a pick that joined removes it. Checked
  by: `testTakingBackAPickBringsBackTheAgentsMark`, `testCommittingAPickHandsOverTheAgentsMarkToRemove`.
- A wait runs only while ink is pending. Checked by: `testALiftWithNothingPendingWaitsForNothing`,
  `testErasingTheLastPendingMarkEndsTheWait`.
- Nothing pending survives the end of inking. Checked by: `stopInking` → `takeBackHeldInk`.

**Late and concurrent answers**

- The `holdTimer` of an earlier wait: invalidated by every press, commit and take-back.
- A fill already fading: skipped by `HoldFillBand.isLeaving`, so a press after a commit does not
  fade it twice.
- An agent's mark whose ask ended while its pick was pending: not put back (`asks.isAnswer`).
