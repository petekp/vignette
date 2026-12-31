# How Vignette speaks

Every word a person reads in Vignette is clear, short and humble, and it points to what can happen
next. This file holds the rules and the messages written to them, so a
new message matches the ones already there. Change a message here and in the code together.

## Rules

- **Say what happened in plain words.** Name the thing: the thread, the session, the drawing.
  Leave out the mechanism, such as "rollout", "inbox" or "exit 1". The log keeps those.
- **Then say what can happen next, as a possibility.** "You can send it to another one", not "Send
  to another one". The person decides. A message never gives orders.
- **Be humble about what Vignette knows.** Say what Vignette saw, not more: "Codex can't find this
  thread", not "This thread is gone". When the fault is Vignette's, Vignette says so: "Vignette
  couldn't render the drawing".
- **Keep the way forward in view.** Nothing is lost when a send fails, since the drawing is still
  there, so a message points at the next try rather than at the failure. A queued send says when it
  will be read.
- **Fit the card.** A headline is two or three words, plus the session's title when it names one.
  The card cuts a title that is too long. A reason is one or two short sentences, about 60
  characters, since it sits under the headline on a card.
- **"The log has details."** is how a message points at the log. Use it only when the person can do
  nothing else.
- **Contractions, and no exclamation marks.** "couldn't", "can't", "isn't".

## Messages

### A send, on its card (`SendOverlay`)

| State | Headline | Reason |
| --- | --- | --- |
| Waiting to send (the line has not gone yet) | Sending to *session* | Button: Don't send |
| Sending | Sending to *session* | |
| Starting the session, which was not running at Send | Starting in *session* | |
| Sent | Sent to *session* | |
| Queued: Codex holds the line while a turn runs, or while a command waits for approval | Queued for *session* | Codex reads this when its current turn ends. |
| Queued: Codex holds the line while its question waits for an answer | Queued for *session* | Codex reads this after you answer its question in Codex. |
| Queued: the thread's last turn was stopped | Queued for *session* | Codex stopped its last turn. You can resume the thread in Codex. |
| Queued: no Codex engine has the thread open | Queued for *session* | Codex reads this once you open the thread in Codex. |
| Queued: the thread is archived | Queued for *session* | Codex reads this once you unarchive the thread in Codex. |
| Queued: Codex has the thread open and has not taken the line after 15 seconds | Queued for *session* | Codex hasn't picked this up yet. You can check the thread in Codex. |
| Queued, Don't send pressed, Codex had already started the line | Sent to *session* | Codex had already started on it. |
| Queued, Don't send pressed, Codex refused to remove the line | Queued for *session* | Vignette couldn't remove it. You can delete it in Codex. |
| Not confirmed in time | Check *session* | Codex didn't confirm it. It may still have arrived. |
| Antigravity's `agentapi` gave no answer in 15 seconds | Check *session* | Antigravity didn't confirm it. It may still have arrived. |
| Not sent | Not sent | One of the reasons below |
| A reply that could not be shown | Reply not shown | You can ask *agent* to send it again. / Vignette couldn't save the reply. The log has details. |
| A live ink note whose session waits on the person: a permission prompt or a question in Claude Code, or a question in Codex | Waiting for you | *session* is asking you something in its terminal. / *session* is asking you something in Codex. Button: Show session |
| A live ink note whose session finished with nothing to show as a result card, or whose window changed while the person was using it, while its card is on the screen | Done in *session* | |
| A live ink note whose session's turn was ended by an error | Didn't finish | *session* ran into an error. Button: Show session |
| A live ink note whose session's turn the person stopped in the session's own app | Stopped | *session* was stopped before it finished. Button: Show session |

*session* is the session's title as the toolbar or the live ink note showed it when Send was pressed: the herdr tab's label, else the session's name, with a suffix when two sessions share a title. `SessionMenu.cardTitle` decides it. A session that Send starts has no title yet, so the card names its project folder instead.

Pressing Don't send says nothing. The press is the confirmation, the ring and the button go with
it, and "Not sent" is the headline for a failure, not for a choice.

### The tab on a card (`CardTab`)

| Card | Tab | Folded on a narrow card |
| --- | --- | --- |
| An agent pushed it | From *sender*, else From *Agent* ("From an agent" with no name). A card too narrow for From *sender* says From *Agent* | The logo |
| An agent's card that asks a question | From *sender* · Asks, else From *Agent* · Asks | The logo and a question bubble |
| A person's screenshot that was sent | Sent to *session* | The logo and a paper plane |
| A person's screenshot whose line Codex still holds in its queue | Queued for *session*; on hover the clock is a Don't send button whose help is the queued reason | The logo and a clock |
| An agent's card sent back to the session it came from | From *sender* · Replied, else From *Agent* · Replied | The logo and a check |

*sender* is the name of the session that pushed the card: the agent's `from=`, else the session's Herdr tab label or its own name, as its session menu row says it without a suffix. The card says From *Agent* until Vignette has the name.

The editor says the same words, From *sender*, else From *Agent*, in the line above an agent's title, with the logo before them. That line names who the picture is from. What was sent back is said beside it, below.

### What was sent, above the picture in the editor (`SentLineView`)

| Where | Words |
| --- | --- |
| The line | Sent to *session* · 3 min ago · 2 comments, then the message. "just now" in the first minute, and no comments when there were none |
| The line on an agent's picture sent back to its session | Replied · 3 min ago, then the message |
| The line, with older sends | 2 earlier |
| An older send without a message, in the list | Sent without words. |
| VoiceOver, on the line | Put back: *the message* |

*session* is the title the send's notice showed, as above.

### Why a send did not go (`SubmissionOutcome.reason`)

| When | Reason |
| --- | --- |
| The Claude Code session ended | This session has ended. You can send it to another one. |
| The Claude Code session was cleared | This session was cleared. You can send it to another one. |
| Codex has no such thread | Codex can't find this thread. You can send it to another one. |
| The Codex thread is archived | This thread is archived. You can unarchive it in Codex or send to another one. |
| Codex's engine can't be reached | Codex isn't running. You can send again once it's open. |
| No Codex on this Mac | Sending to Codex needs the Codex app or its CLI. |
| Antigravity has no such conversation | Antigravity can't find this conversation. You can send it to another one. |
| The Antigravity conversation is archived | This conversation is archived. You can unarchive it in Antigravity or send to another one. |
| Antigravity is not running | Antigravity isn't running. You can send again once it's open. |
| Antigravity runs, but its hub file is gone or changed, or its server refuses the check in a way Vignette doesn't know (ADR 0036) | Vignette can't reach Antigravity. An update to Antigravity may have changed how. The log has details. |
| Antigravity's server didn't answer the check in time, or answered with a server error | Antigravity didn't answer. You can send again. |
| No `agentapi` in the Antigravity app | Sending to Antigravity needs the Antigravity app. |
| `agentapi` did not run | Antigravity couldn't take it. The log has details. |
| `agentapi` refused it | Antigravity: *its own words* |
| Herdr did not open a tab for a session that was not running | Vignette couldn't open a Herdr tab for Claude Code. The log has details. |
| The started session, or one whose `hc run` gave no answer, had no inbox 45 s later | Claude Code didn't open in time. You can send again once it's running. |
| Codex did not start | Codex couldn't start. The log has details. |
| Codex refused it for a reason Vignette has no words for | Codex: *its own words* |
| Anything else | Something went wrong in Vignette. The log has details. |

### Before the request is stored, beside Send's "Not sent"

| When | Reason |
| --- | --- |
| The drawing did not render | Vignette couldn't render the drawing. The log has details. |
| The request could not be written, when it was made or as its line was about to go (`SubmissionOutcome.notSaved`) | Vignette couldn't save the request. *the system's words* |
| Anything else | Vignette couldn't send the drawing. The log has details. |
| The screenshot is gone | Vignette can't read *name*. It may have been moved or deleted. |

### The annotator's bar

| When | Tooltip |
| --- | --- |
| Reply is unavailable: no message, and the agent's drawing as it sent it (`AnnotatorToolbar.Model.nothingToReplyTip`) | Add a message or draw to reply |

### The decision rail of an answered question (`DecisionRailView`)

| When | Words |
| --- | --- |
| Over the option picked | Your answer · 13 min ago |
| Under it, when the person wrote with it | The message in quotation marks |
| The answer's turn runs | *Agent* is working on it |
| A picture came back since the answer | *Agent* sent a picture back · Show |
| To pick again, and to leave it | Change answer, Keep my answer |
| An option that can't be undone, sent before the answer | sent earlier |
| The message box | Add a follow-up |
| Send with another pick | Change to *title*, Change to 3 choices. A title over 20 characters gives way to its letter |
| Send with only words or a drawing | Send |

### Undo and Redo in the Edit menu, and VoiceOver after each (`StepName.title`)

Each follows "Undo" or "Redo", as in Apple's editors: "Undo Arrow", "Redo Typing". Plain "Undo"
and "Redo" when there is nothing to take.

| Step | Name |
| --- | --- |
| A rectangle, an ellipse or an arrow drawn | Rectangle, Ellipse, Arrow |
| A typing session, on the image or in the message field | Typing |
| A drag or a nudge | Move |
| A resize | Resize |
| An arrow bent | Bend Arrow |
| An arrow's end dragged | Move Arrow End |
| Cmd+D or an Option-drag | Duplicate |
| Delete | Delete |
| A paste or a drop, on the image or in the field | Paste |
| A cut, on the image or in the field | Cut |
| Agents' marks joining the open drawing | *Agent*'s Marks, as in "Claude's Marks"; "Agent's Marks" without one name |
| A comment posted on a pin; an edited one is Typing, an emptied one Delete | Comment |
| A pin resolved with its ✓, its draft posted with it | Resolve |
| A resolved pin reopened | Reopen |
| A box made a comment, with its first comment; also Cmd+Z before that comment | Convert to Comment |

### Undo and Redo in the stack and the annotator (`UndoTimeline.Name`)

The same form as the editor's, in Finder's words where Finder has the action. Plain "Undo"
and "Redo" when there is nothing to take; Cmd+Z then beeps. While a screenshot is in the editor,
the editor's own step names come first (the table above).

| Step | Name |
| --- | --- |
| Delete, which moves the files to the Trash | Move to Trash |
| Stitch | Stitch |
| A screenshot opened in the annotator, or another opened in its place | Open Drawing |
| The annotator closed | Close Drawing |

### Settings switches

Their words are in [voice-settings.md](voice-settings.md).

### Setup's shortcut page, after the hold (`SetupBanter`)

These lines break the rules above on purpose. Pete wrote them, and they stay word for word. They
are `SetupBanter.script`.

### Warnings at the top of the Settings window's General tab

| When | Title | Line under it |
| --- | --- | --- |
| The last settings write failed and no later one has succeeded (`Settings.notSavedNotice`) | Settings not saved | Vignette couldn't write to *file*. It tries again with your next change. |
| The file could not be created at launch | Settings can't be saved | Vignette can't write to *folder*. Changes last until it quits. |
| The file is there and could not be read at launch | settings.json could not be opened | Vignette is using the default settings and left your file as it was. Changes last until it quits. Open Vignette again once the file can be read. |
| The file did not parse at launch and was set aside | settings.json could not be read | Vignette is using the default settings. Your file was kept as settings.json.invalid. |
| The file did not parse and could not be set aside | settings.json could not be read | Vignette is using the default settings and will not save changes until the file is fixed. |

*file* and *folder* are the settings file and its folder, written with `~`. A failed write can follow
a launch that set a bad file aside, and then both warnings show, Settings not saved first.

### The menu bar menu's warnings, when the screenshots folder can't be read

The menu lists these under its switches, after a separator, with a warning sign, among the things it
can fix. A folder that fails to read for a reason other than a refusal shows after
`ui.unreadableFolderSeconds`. It is greyed, since there is nothing to click. The line under the
title shows on macOS 14.4 and later.

| When | Menu item | Line under it | The intro's popover, alone |
| --- | --- | --- | --- |
| macOS refused the folder | Allow Access to Your Screenshots… | | Vignette can't open your screenshots folder. Click the icon to allow it. |
| The folder isn't there | Can't Find Your Screenshots Folder | Vignette keeps looking for *folder*. | Vignette can't find your screenshots folder. It keeps looking. |
| Opening or listing it fails | Can't Read Your Screenshots Folder Yet | macOS isn't letting Vignette read it. Vignette keeps trying. | macOS isn't letting Vignette read your screenshots folder yet. Vignette keeps trying. |

*folder* is the watch folder, written with `~`. With other things missing too, the popover lists
them under "Click the icon to:", where these two read "See why Vignette can't find your screenshots
folder" and "See why Vignette can't read your screenshots yet".

The shortcut, pressed when the folder is why there is nothing to show, opens the intro's popover
under the icon with these (`foundNothing`):

| When | Popover title | Line under it |
| --- | --- | --- |
| macOS refused the folder | Vignette can't open your screenshots folder | Click the icon to allow it. |
| The folder isn't there | Vignette can't find your screenshots folder | Vignette keeps looking for *folder*. |
| Opening or listing it fails | Vignette can't read your screenshots folder yet | macOS isn't letting Vignette read it. Vignette keeps trying. |

### The menu bar menu's shortcuts (`HotKeySpec.glyphs`, `HotKeySpec.holdLabel`)

| Item | With a double tap | With a key combination |
| --- | --- | --- |
| Show Recent Screenshots | Right Shift ×2 | ⇧⌘6, in the menu's shortcut column |
| Draw on Newest Screenshot | Right Shift ×2 and Hold | Hold ⇧⌘6 |

### Live ink

Live ink's messages are in [voice-live-ink.md](voice-live-ink.md).

### A copy, on its card ("Not copied")

| When | Reason |
| --- | --- |
| The screenshot did not read | Vignette couldn't read the screenshot. |
| The rendering could not be written | Vignette couldn't save the drawing. |
| A stitch's pieces hold pins and one could not be read, on that piece's card (`Stitch.refusal`) | Vignette couldn't read this screenshot, so it made no stitch. |
| A stitch's pieces hold more than 99 pins between them, on the first piece's card | A stitch holds up to 99 pins. These hold *n*. |

### The end of a copy's comment list (`CommentList`)

| When | Line |
| --- | --- |
| One pin did not fit under the cap | 1 more pin didn't fit. You can read it in Vignette. |
| More than one | *n* more pins didn't fit. You can read them in Vignette. |

### Pins in the editor (`PinPopover`, `Pin.spokenName`, `EditorView+Pins.swift`)

Their words are in [voice-pins.md](voice-pins.md).

### An agent showing a screenshot (`ShownOverlay`, `Shown`)

A card an agent showed with `vignette://show` says who showed it, in the tab's own words, and the
agent's line under them. While the notice says the tab's words, the tab gives way, so a card never
says the same words twice.

| Where | Words |
| --- | --- |
| The notice's headline | From *sender*, else From *Agent* ("From an agent" with no name) |
| The notice's second line | The agent's `message=`, at most 60 characters, cut at a word with an ellipsis |
| The notice, to VoiceOver | From *sender*: *message*, else From *Agent*: *message* |
| VoiceOver, once per call | *sender* showed you a screenshot; *sender* showed you 3 screenshots, with *Agent* when `from=` gave no name ("An agent" with no name) |

### A drawing, on its card ("Not saved")

| When | Reason |
| --- | --- |
| The editor's drawing could not be written after the editor let go of it (`Drawings.notSaved`) | Vignette couldn't save the drawing. The log has details. |

After Done, "Not saved" takes the place of Copied.
