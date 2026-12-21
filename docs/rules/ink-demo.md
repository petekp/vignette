# The Live Ink tab's masthead

The top of the Live Ink tab in Settings is a lit screen with its light soft round it. It plays a loop
over two simulated apps. In each scene the pointer holds the chord and circles part of one app.
It writes a note about that part and sends it, then moves on to the other app. The part takes a
new look, and the next scene starts there.

- `InkDemoScript.swift` is the loop as data: the scenes, each scene's beats and their times, the
  camera's framings and the pointer's path. It is pure, and `Tests/InkDemoScriptTests.swift`
  plays it without a window. Change the timing there, not in the player.
- `InkDemoDesktop.swift` and `InkDemoApps.swift` draw the simulated desktop at about three times the
  size it shows at with the camera out, so its words stay sharp with the camera in. Each part the script
  circles has a fixed frame (`InkDemoDesktop.frame(of:)`). Move a part there, never by layout, or
  the loop misses it.
- `InkDemoPlayer.swift` plays the script on setup's stage (`SetupInkStage`), with live ink's own
  pen, marks and note, as setup's demo does. The ink and the note are drawn at their true size
  over the screen, not through the camera. The camera holds still while there is ink, so the ink
  stays on its part.
- The note is aimed at a made-up session and has no `onAsk`, so Send sends nothing.
- `InkDemoMasthead.swift` is the screen, its light, the pointer and the keys. The light has room
  round the screen inside the masthead's frame (`glowRoom`), and nothing clips the frame, so no
  edge cuts the light off.
- The demo is only a picture to the real pointer. Nothing in it takes clicks, focus or keys, and
  the pointer keeps its own cursor over it: the masthead does no hit testing, and the note's window
  lets the pointer through (`HangingPopover.ignoresPointer`).
- With Reduce Motion, the camera cuts between the same framings, and each cut dissolves over
  `InkDemoMasthead.dissolve`. A dissolve moves nothing, so it keeps its length. With `ui.motion`
  at 0 and Reduce Motion off, as a script sets, the demo does not play.
- The hold between the pen lifting and the note opening lasts live ink's own default
  (`liveInkHoldSeconds`). Live ink's own light fills the loop (`LiveMarksLayer.fillHeld`), started
  by `holdBegins` and faded by `holdEnds`. Keep those calls thin, so a change to the light shows
  here unchanged.
- Two parts live ink does not have yet are empty in the player: `focusBegins` and `focusEnds`
  (the focus that follows the circle), and `resultArrives` (the session's answer). Each will call
  live ink's own part; the masthead never draws its own copy.
