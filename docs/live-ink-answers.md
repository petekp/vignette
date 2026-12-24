# Live ink: answers

How an answer is read, streamed in and drawn, and how its focus mark pulls the eye. The rest of live ink's rules, and which file owns which part, are in `docs/live-ink.md`.

- In `[live-ink] answered … marks=<n> thrownOut=<n>`,
  `thrownOut` counts the marks the responder gave that point at nothing, such as a box in pixels
  rather than thousandths. They are thrown out as the answer is read, before `drew answer` counts.
  A session's answer is read strictly instead (`LiveAnswer(json:strict:)`): the reply helper
  refuses one with a mark it would throw out and names the mark, since the session can fix it. A
  mark whose words are not found on the window falls back to its box (`AnswerMark.target`), and is
  left out without one, counted in `drew answer … dropped=<n>`. Once the answer is drawn, on the
  window or as a card, Vignette writes its receipt again with `notDrawn`, the indexes of the marks
  left out, and the helper, which waits up to 5 s for that, prints them with their words.
- The answer streams in: `say` shows as the reply as its words arrive (`LiveAnswer.partialSay`).
  The reply is a popover from the overlay it is drawn on (`ReplyPopover`), and for an ask with words
  it is the conversation the note became: the person's question where the note's field had it, then
  a row with the agent's logo and the name where the note's target had them, then the reply's words
  under the row. `ReplyContent.layout` and `NoteLayout` share every size, so the question and the row
  do not move when the note hands over or when the answer comes. The question greys once the answer
  has words. A follow-up puts its words in as the question and empties the answer. The conversation
  is the note's width, 300 pt, or as wide as its buttons. It has no backing: it keeps the note's
  translucency. Its words take the glass's vibrancy, as the question's label does, so over a dark
  window they stay darker than the greyed question (`docs/live-ink-conversation-2026-10-17.md` has
  the contrast). `Mark.quote` keeps the question and `Mark.answerer` the row's name, which for a
  session is the title the note's target showed; neither is written to a file. Beside its ink, as
  on any side edge, AppKit keeps the body centred on its arrow, so a conversation that grows
  downwards also rises. A whole
  answer with no reply up yet hangs the reply from its first pointing mark, off the middle of a
  circle's or a box's side or from an arrow's tail, so the words lead along the mark to what it
  points at. That mark's label is placed with the reply, so neither covers the other. An answer that
  points at nothing, an answer in steps, and a reply that streams in hang it from the person's first pin.
  A reply already up, a conversation or a streamed reply, stays where it hangs as it grows
  (`LiveAnswerLayout.grown`). It grows and shrinks on a spring in the time AppKit takes for the same
  change (`ReplyPopover.grow`), with the popover's own animation off: that one holds the main thread
  until the window has its new size. The answer's marks and words are drawn first, and its buttons are
  made as the reply takes its first step (`isAboutToGrow`). It is tried below, above, right and left of what it hangs from, and
  may hang past the window onto the visible screen (`Scene.screen`). The reply is still a text
  `Mark`, with where it hangs in `Mark.popover`, so it follows its window, and
  Esc clears it. Its window lets every click through, as a note on the overlay does. The answer's
  × and actions are panels of their own, child windows of the popover's window
  (`ReplyPopover.carry`), so they take its layer: a window raised over the answer covers them, and
  they move with it. On macOS 15 a button inside the popover took the person's keys from their app
  (`docs/live-ink-look-2026-10-07.md`, step 6). The buttons are the answer's actions, then Reply,
  as AppKit's push buttons (`LiveAnswerActions`). macOS draws them as it draws controls in an app
  that is not frontmost, which Vignette never is while an answer shows, so none is filled with the
  accent colour. The reply is never narrower than the row, or than the field with Cancel (`ReplyContent.size`'s
  `foot`, from `LiveAnswerActions.room`). Reply
  gives the row's place to a field and Cancel in the same panel, which takes the keys only while the
  field is up, as the note does. Return sends what was typed; Cancel, Esc (the Esc rule, `docs/live-ink-esc.md`), Return with nothing typed
  or a click elsewhere puts the buttons back. The field keeps its words when it closes, and the next
  Reply opens with them; a send clears them. The words belong to the answer (`LiveAsks.Ask.draft`),
  not the panel, since the panel goes whenever the reply is out of sight, as when its window is
  minimized, and comes back with it. An action's click and a typed reply are one follow-up (`LiveInk.respond`):
  the buttons go (`LiveInk.hideActions`), and the reply
  quotes the person's words and carries the thinking light with the answer's marks. The responder
  takes them as a follow-up ask. The next answer takes the reply's place where it hangs, with
  buttons of its own. While the next reply streams, the earlier answer's other marks are set aside
  (`LiveAsks.Effect.setAside`, `LiveWindows.setAside`): they are hidden where they are. They go once the next answer is drawn, and the × finishes them
  with the rest. A follow-up that fails or is stopped before then puts the answer back as it was
  (`Effect.restore`, `LiveInk.restoreAnswer`): the set-aside marks show again,
  the buttons come back, typed words wait in Reply again, and the reply's row gives the reason
  (`Mark.notice`), wrapped so all of it shows. A failure after the next answer
  is drawn says why in the reply's row, as for any ask. Closing the field gives the keys back through
  `FocusReturn`, as the note does. A popover's window can be key, and macOS makes the reply's key when a panel that
  held Vignette's keys closes, even after Vignette let go; the keys would stay with Vignette and the
  glass turn light, so the reply lets go at once (`ReplyPopover.letGoOfKeys`, `[live-ink] reply let
  go of the keys`). The marks draw themselves on when the answer is
  whole (`LightMarkLayer.drawOn`). `LiveAnswerLayout` places them in global points inside
  the page (a browser's web area, from Accessibility, else the window), clear of the person's ink,
  the window's text and each other, and no note covers what the answer points at: a circle round a
  long line is a box, and a circle on an area of the person's is an arrow. A label touches its mark
  where a hand writes one (`LiveAnswerLayout.handSpots`): at an
  arrow's tail, on the side away from its head, or against a circle's edge, with the arrow's side
  chosen for where its label fits. Later arrows come from the first one's side, with their tails
  level with its tail, so the labels stand in a column. Labels are `Mark.isLabel`, drawn without
  the agent's badge, so only the reply names the agent. Each of an answer's marks keeps its offset on
  the window it was placed on, as the person's pins do. An area counts as its outline, not
  its whole box (`LiveAnswerLayout.strokes`), so one round a whole page leaves room inside it.
  An action
  may name the marks it acts on (`LiveAnswer.Action`, `{"title", "marks"}`, by index), and pointing
  at its button fades the answer's other findings (`LiveWindows.light`). They are agent `Mark`s on the same surfaces, so
  a click makes a shape the person's pin and Esc clears them, and they stay until their answer's × or Esc
  closes it. Notes on
  the overlay are `NoteLayer`s, a bitmap `Mark.draw` makes on the main thread, not `MarkLayers`,
  which draws a drawing on an image. The reply is the exception: its popover draws it.
- An answer's `focus` mark pulls the person's eye to its target, as a camera racks focus
  (`LiveFocus.swift`). It draws no stroke. The layout gives it the target's rect, padded 8 by 6 pt,
  or with `zoom` the lens's rect, so labels, the reply and the other marks keep clear of it and the
  reply can hang from it. When the answer is shown, Vignette captures the window once, without its
  own overlays, and `FocusPicture.make` softens it off the main thread. Rack focus blurs the window
  5 pt, keeps 20% of its colour and dims it 10%, or 35% on a dark window. A mask cuts the target out
  of that picture with an edge that softens over 16 pt. The loupe blurs the window lightly, dims it
  22%, or 45% on a dark window, and shows the target at 1.7× under a lens with a rim and a shadow.
  The picture sits under every other mark, so the person's pins, the labels and the reply stay sharp.
  Several focus marks make a tour. One shows at a time, and the next comes in before the last goes.
  Each holds for the reply's sentence about it, read at 0.3 s a word, at least 2 s; the last holds
  at least 2.5 s and then lets go. The reply moves to hang from each stop, with that stop's label
  put back beside it (`LiveAnswerLayout.placed`'s `tour`). It keeps its side when it can and
  slides there on a spring over 0.45 s (`HangingPopover.slide`), since AppKit moves a popover in one
  frame when its positioning rect changes; it stays at the last stop when the tour ends. While a
  stop shows, the window's other marks fade to 20% over 0.18 s (`LiveInk.lightStop`): all but the
  stop, the reply, and the person's pins centred on the stop's target or round it; an area that only
  grazes it, as one round the next line does, fades. `LiveWindows` keeps each mark's strength,
  so a mark hidden with its minimised window comes back faint. They come back when the
  focus lets go. The focus
  lets go at once on a key, a click, a scroll, the ink chord, or the pointer moving 120 pt from
  where it was when the focus came in. A key is heard only while Vignette is trusted for
  Accessibility, which the chord already needs. A focus comes in over 0.45 s and leaves as every
  answer mark leaves (`LiveMarksLayer.removalFade`). In an answer in steps it is a
  circle, since a step is something to click. It is a circle too on no window, such as the desktop,
  since there is no capture to blur, and when the capture fails every stop shows at once as a
  circle with its label (`LiveInk.showUnfocused`). `Mark.focus` carries the target and the picture and is
  never written to a file. A mark pinned to a window moves into the window's coordinates with its
  focus (`LiveWindows.translated`). `[state] liveInk.focus` names the stop shown and whether it
  zooms, and `[live-ink] focus` lines log each stop and why the focus let go.
