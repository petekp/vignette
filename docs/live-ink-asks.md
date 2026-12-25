# Live ink: asks

Asks to the responder, what an ask sends, Vignette's own words about an ask, and the debug commands and `[state]` keys for asks. The rest of live ink's rules, and which file owns which part, are in `docs/live-ink.md`.

- Asks go to the responder one at a time, in the order sent, in the same conversation, so each
  knows the ones before it (`LiveAsks`, `Effect.send`). Each takes its picture as it is sent, so it
  shows what the person pinned then, and waits with its pins carrying the thinking light until the
  ask before it has answered, failed or been stopped (`[live-ink] waiting`, then `sending`). `LiveInk.held`
  holds what each waiting ask will send. A note to a session waits for none of them.
  Every answer stays beside its own pins until its × or an Esc closes it, and a new ask takes none
  off. The × on an answer or a failure finishes it and the pins only it was about: a pin another answer on the
  screen is about stays. The × on a question still running stops it as Esc does (`LiveInk.closeAnswer`,
  `cancelAsk`): its pins are unsent again with their words, and the field opens on the newest. No field opens while a comment
  field or Reply's field is up, words have been heard and are still settling, or the stack or the annotator is up
  (`LiveInk.fieldMayOpen`): the pins wait unsent. An ask that sent itself as the person stopped talking takes its
  pins with it, as with Esc. The responder's
  turn stops when it was this ask's, so the next ask goes at once. A follow-up still running shows no ×
  (`LiveAsks.offersDismiss`); Esc stops it. Esc can't stop a note to a session with no send grace, so its ×
  only closes it, and its pins go. A new reply, its marks
  and the next note keep clear of the answers already up, which `LiveInk.scene` adds to the
  person's notes as things to avoid. Only one answer's focus or steps run at a time: a newer
  answer's take over. However an ask ends, `LiveAsks` says so first (`Effect.ended`; a follow-up's `restore`).
  `LiveInk.release` then lets go of what was kept for it: what it would have sent, its note, its ×,
  its buttons, and its steps or focus. The responder holds at most one ask it has not sent: during
  its warm-up, or until an interrupted turn ends (`LiveResponder.pending`). Clearing the screen ends
  every ask, those waiting too, and stops the responder, which drops the ask it holds with no answer
  and no failure.
- An ask is answered by a responder, Claude Code's or Codex's. `docs/live-ink-responders.md` says
  which one answers, how each runs with no tools, and how each stops one turn.
- The pins sent together are one ask. Its JSON lists them as `pins`, each with its number `n`, its point `at` or
  its area `box`, its `words`, and `new` on the ones this ask adds (`LivePacket+Pins.swift`,
  `LivePacketPinsTests`). Pins asked about before are listed too, so the agent knows what stands beside its
  answers. `note` holds the words only when there is no new pin, as for a question about the window under the
  pointer or a follow-up. The system prompt says how to read them (`LiveResponderPrompt.swift`).
- `LivePacket` is the ask's content, built in about 300 ms: a ScreenCaptureKit capture of the
  topmost window under the pins below the Dock's level (the Dock has a window over the whole screen at
  its level), Vision's accurate text lines read before the pins are drawn in, with ids, the person's
  pins drawn into the picture and listed, and the app, title and the Accessibility document
  or web area URL. The picture is of the whole window, not only the part round the pins: a crop round a
  circled total lost the word "Total" beside it, and the whole window was answered as fast (tried 2026-10-04). An ask sends the pictures, then the lines of the window's text nearest the pins, up
  to 4,500 characters, as plain lines (`t2 12 34 640 14 words`: id, box, words), then the rest as
  JSON, so the words come after the long parts. Boxes are in
  thousandths of the picture both ways; as JSON objects the same lines cost nearly twice the tokens.
  An answer names a line by id only among those sent, and other text by its words or a box.
  Pins asked about on more than one window, or on a window and on none, get a picture of the screen
  instead. So does a pin over a window above the status bar's level, such as an open menu, because a
  window's own capture leaves the menu out. The picture then covers the menu as well. The unsent pins
  are planned and captured as the newest is placed, while the menu is still open. An ask about those
  same pins uses that plan and capture. `LivePacket.Plan` decides which picture an ask gets, and
  `Tests/LiveAskPictureTests.swift` tests it. The screen's picture is the
  part of the newest pin's display that those windows' frames cover. It shows only what the pins are
  on: their windows, a menu it is over and the desktop. Other windows, Vignette's too, are left out,
  and every pin is drawn in with its number, but for one on a floating panel or an alert. The picture leaves
  that window out, so the pin would sit on what is behind it (`LivePacket.onPanels`). Marks take their brightness from a capture as the person
  sees it, kept on the Mac. A mark at a part left out is not drawn (`LivePacket.target(of:sent:)`). A pin is covered
  when a normal window in front of its own window overlaps it. A window of the pin's own app
  covers it only when it is at least 200 by 200 pt (`LivePacket.ownAppCoverSize`), since an app's
  sheets and title bar windows sit over its own window. A pin is outside when it is past that
  display. Each window that holds a covered or outside pin is also sent alone, with its
  pins drawn in as in the screen's picture. The JSON's `alone` says which pins each
  of those windows holds, and which of them are covered or outside. The answer's marks go on the
  screen's picture only, each pinned to the window under it (`LiveInk.put`, `eachOnItsWindow`). The
  responder is told to say in words what it finds at a covered pin. A new pin that no picture shows, such as
  one on the desktop of another display, still goes with its words, marked `unseen`
  (`LivePacket.named(in:new:)`, `pinItem`). The responder is told to say that it can't see what that pin points at. The text lines are Vision's
  reading of that picture. No page or URL is read. A note to a session gets the screen's picture, and its line says which pins a window
  covers. The person's pins are kept by number, across windows (`LiveInk.shownMarks`).
  Ink across a line garbled what Vision read of it, and the fast level garbled code. A follow-up to the same window showing the same text,
  in the same conversation, sends no picture, only the nearby lines not sent yet. Capturing needs Screen Recording, which the switch asks
  for when turned on (`ScreenRecording.request`, macOS's alert, once); a row under the switch and
  the menu's warning item for it open its pane. A macOS prompt is never the window
  a pin is on; the note takes its keys back after it (`SystemPrompts`).
- Vignette's own words about an ask (a failure and why) go in the conversation's row, after the
  name (`Mark.notice`, `LiveAsks.Effect.notice`), and wrap there. A reason whose subject is the
  answerer, such as "Claude couldn't answer", goes on from the name in the row instead of repeating
  it. "Claude Code isn't signed in" names something else and follows a dot.
  An ask with no conversation says it in a reply of its own hung from its first pin, which is that ask's
  answer, with its own ×. It is not a pin: the next ask is not about it.
- `live-ink-ask?message=` (debug) puts its words on the pin the field is on, or the newest, and sends as ⌘Return does, and `&session=<id>` sends to that session.
  `[state] liveInk` adds `new` (how many pins no ask is about), `pins` (`docs/live-ink-inking.md`), `note`, `reply` (the newest ask's reply
  popover's frame while it is up), `actions` (each button's words
  and frame, for the newest answer with buttons), `replyField` and `replyCancel` (that
  answer's field's and Cancel's frames while they are up),
  `noteTarget` and `responders` (`docs/live-ink-responders.md`), `asks` (each ask, oldest first: its id, phase, how many marks it is about, whether
  it sent a picture, whether it went to a session, why it failed, and the reply's length), `ask`
  (the newest of them), `queued` (how many asks to the responder wait for an earlier one), `escape`,
  `escapeHeld` and `escapeAfterRelease`, and each mark's
  `id` and `agent`. A script that polls asks for `state?section=liveInk`: the whole report runs to tens of KB, and twice a second it rotated the 5 MB log twice in one take; `app.screenRecording`
  says whether captures are allowed. The overlay rests under floating windows, so a test window that floats keeps the ask on it and must be lowered to be looked at.
