# What the editor says was sent

Read this before changing `SentMessage.swift`, `SentLineView.swift`, `SentMenu.swift`,
`SentWordsCard.swift`, `PressArea.swift`, `AnnotationController+Sent.swift` or
`ScreenshotRequests+Sent.swift`.

- A picture whose message a session has opens with an empty message field, and a quiet line above it
  says to whom and when it went, and the words. A picture sent without words has the line too.
- The records decide it (`ScreenshotRequests`), not the field. The words leave the field once, when the
  newest send of the file has arrived (`hasLine`) and carried exactly them (`settleField`). They stay
  while the send can be taken back, while a queue holds it, after a send that failed or may not have
  arrived, and when they were edited since. Words put back in the field are a new message.
- `Record.fieldSettled` is written after the drawing's file (`storeEmptiedField`). The other way round,
  a crash between the two would bring sent words back as unsent.
- Leaving the field is not an undo step. The history loses its message steps
  (`EditorHistory.withoutMessages`), so Cmd+Z never brings back words a session has. With the picture
  open, `UndoTimeline.messageStepsLeft` moves the depths it holds down by as many.
- With the picture open, the words fade out of the field before it empties, and a close during the fade
  empties it at once (`finishLeaving`). Text being composed and an `@` search are left alone; the next
  opening asks again.
- The opening asks only `hasSent`, one attribute read, and keeps a fixed height. The records are read
  after the title shows, and the line then fades in. Add nothing to `prepare` for it.
- The line shares the sender's row, against its right end, when that leaves it `ui.sentLineMinWidth`.
  Else it has its own row nearest the picture. `AgentTitleView.fit` settles that at the fitted frame, so
  a zoom never moves it. Short of room, it drops the comments, then the session's name, before the words
  get less than `leastWords`; the logo still says which app. Pointing at a cut line shows all of it
  (`SentWordsCard`).
- A press on the line reaches it through `AnnotationWindow.sendEvent`, which hands it over before the
  window becomes key, so the message field keeps its keys and caret. The words go in at the caret as a
  paste, one undo step (`AnnotatorToolbar.insertInMessage`). A line without words is not a button.
- "2 earlier" opens a menu of the older sends, newest first (`SentMenu`).
- `[state] annotator.sent` has the line's frame, the frame of "2 earlier", the number of sends and of
  characters, and whether a press does anything. It never has the words, and neither does the log.
