# The add command and the agent title

`add` is the exception to the `file=` rule in `docs/rules/driving-the-app.md`, and it takes two
paths that rule does not cover.
`add?file=` copies an image in from anywhere and the watcher then reports it like a capture,
minus the copy and annotate toggles (`&annotate` opens the editor; `FolderWrites.add`). `&agent=<name>` says which
agent is pushing it: the name is recorded on the copy as the `com.petepetrash.vignette.agent`
extended attribute (`Agent.swift`, `xattr -l` shows it) and the card gets a white "From <Name>" tab
with the vendor's logo when `Resources/agents/<name>.svg`, or `<name>.png` for a mark that exists
only as a picture, has one (`Agent.logo(for:)`).
The name in the tab is the session's when it is known: "From vignette", else "From Claude". The
session's name is the sender, recorded as `com.petepetrash.vignette.sender` (`Agent.record(sender:on:)`).
`&from=<name>` gives it, one line cut at a word to `Agent.maxSenderLength` (40) characters with an
`[add] warning` (`Agent.cleanSender`). A push that names its session and gives no `from=` asks the
session list (`SessionListing.senderName`) for the name the session menu gives it, its Herdr tab's
label else its own name, without the suffix that tells equal titles apart. A session with neither
has no name, and its card keeps "From Claude". The card comes up at once and says "From Claude"
until the list answers, then the name in place (`ThumbnailController.refreshSender`); Claude
Code's list answers about 70 ms after it is asked, so the name is usually there before the card.
`[add] sender found session=… after=…ms` or `[add] sender not found …` logs the answer. An answer
that comes after a later push changed the file's session or gave its own name is dropped. A logo
that is a single black shape, like Codex's, is listed in `Agent.oneColourLogos` and drawn in the
colour of the text beside it.
The tab sits in the card's top-right corner, `CardView.buttonPad` in from its edges, and never
reaches past the card (`AgentBadge.swift`). When the whole capsule does not fit inside the card's
drawn width with that margin on both sides and between it and the selection circle in the top-left
corner, it folds to the logo alone in a circle, or to
`Agent.fallbackSymbol` for an agent with no logo (`AgentBadgeFit`). It says its words again once
the card has `AgentBadgeFit.hysteresis` (4 pt) more room than it needs, so a pinch held near the
edge does not fold and unfold it with each step of the stack's width. Before it folds, a tab that names its session says the agent's name instead ("From vignette" gives
way to "From Claude", `CardTab.shorterLabel`), with the same hysteresis for each step. "From Claude" needs a card
136 pt wide: a 188 pt card in the stack at its narrowest beside the annotator is 94 pt and folds,
and so does a tall capture's narrow card at full width. The words are measured once per label and
size. The right edge stays put, the logo travels with the capsule's left edge, and the words fade
as the capsule closes over them. A fold that comes with the stack's own spring rides it, so the
capsule moves in step with the card and stays inside it all the way. A zoom sets the width with
animations off, and the fold then runs its own `ui.relayoutDuration` spring. A Cmd+Plus or a fast
pinch narrows the card faster than that spring closes, so `CardView` clips the tab to the card: for
a few frames its left end is cut at the card's edge. At rest the clip cuts nothing, shadow included,
since the tab keeps its margin from every edge. Its accessibility
label is the full words in either shape. Flights, the drag image and a stitch's converge never draw
the tab: it fades out as the card leaves its slot and fades in, in the shape that card's slot
calls for, as it lands. A lone thumbnail follows the same rule at its own width.
The same tab says a card was sent (`CardTab`, `Card.Sent`): "Sent to <title>" with the client's
logo on a person's screenshot, and "From <Name> · Replied" on an agent's card sent back to the
session it came from. Folded, it keeps a paper plane or a check beside the logo
(`AgentBadge.glyph`), only while the folded tab stays clear of the selection circle by the words'
margins (`AgentBadgeFit.keepsGlyph`); narrower, it is the logo alone. An agent's card sent to any other session keeps its "From <Name>" tab. The
send is the `com.petepetrash.vignette.sent` attribute, JSON `{client, id, title, at}`
(`Agent.record(sent:on:)`), which `docs/rules/send.md` says when it is written. A card reads it as
it reads the agent's name, once when the card is made, and the card's tab changes when a send of it
is recorded (`ThumbnailController.delivered`). Replied compares the send's client and id with
`ScreenshotRequests.origin(of:)`, not `Agent.origin(of:)`: a published reply's file has no session
attribute, and its origin is its request. The editor shows no tab.
`&session=<id>` names the agent session pushing it. With `agent=claude` it is a Claude Code
session, recorded beside the name as `com.petepetrash.vignette.session`. With `agent=codex` it is
a Codex thread, recorded as `com.petepetrash.vignette.thread`, the attribute live ink uses for
one. With `agent=antigravity` it is an Antigravity conversation, from the agent's
`ANTIGRAVITY_CONVERSATION_ID`, recorded as `com.petepetrash.vignette.conversation`. The card's bar is then Reply and goes back there. `Agent.record(agent:origin:)` is the one
writer of the name and those attributes. It removes a session an earlier push recorded that this
one does not name, and the earlier push's sender, so a push with `agent=` and no `session=` of a file already in the folder
leaves it with no Reply. It also removes the file's send, which was of the picture this push replaces.
A file already in the folder that has no agent attribute is the person's own screenshot, and `add`
refuses it with `unsupported-type`, naming `vignette://show` (`FolderWrites.add`, ADR 0031). `show`
points the person at a screenshot without writing to it. So only an agent's own image can be
pushed again from inside the folder.
`ScreenshotRequests.origin(of:)` is the one reader: a reply's request, else the file's
attributes (`Agent.origin(of:)`). The id is the pusher's claim. Sending to it
still checks that a live plugin inbox holds that Claude Code session
(`ClaudeCodeConnection.submit`), or that Codex's thread store has that thread (`codex queue
--thread`), or that Antigravity's server has that conversation (`GetConversation`). Anything but a UUID, or a session from any other agent, is not recorded, and `[add]`
still answers `ok` with a warning.
The skill's push helper, `skills/vignette/scripts/push`, writes `add` and `show` for an agent. It
takes `--agent` and the push's fields as options, and adds `session=` from that agent's own
variable: `CLAUDE_CODE_SESSION_ID`, `CODEX_THREAD_ID` or `ANTIGRAVITY_CONVERSATION_ID`. It
percent-encodes each value and opens the URL with `open -g -a <app>`. When the variable is empty
or not a UUID it opens nothing and exits 1, so a push never leaves its session out unnoticed
(`docs/codex-issues.md` C8). A `--file` that is not there but is with a narrow no-break space (U+202F)
before AM or PM, as macOS names a screenshot, is that file, with a `push:` line saying so. Only the
file's name changes, and only a space before an AM or PM followed by a dot or a space, so a folder
such as `Q4 AMER review` keeps its name.
`AgentPlugin.stage` writes the copy's app and URL scheme into its
`app=` and `scheme=` lines, so a fork's or test copy's helper reaches that copy. The repo's copy
leaves both empty, and opens `vignette://` with a bare `open`.
With `--decision`, the helper hands the URL to that app's own binary as `<binary> push` instead of
opening it, and prints the binary's JSON line with its exit code (`docs/rules/decisions.md`). It
needs `app=`, so the repo's copy refuses `--decision`.
`&marks=<json file>` pushes the agent's own annotations with the image: they join the
screenshot's drawing before the card appears (`Drawings.add`), and the command answers once that
drawing is written. That JSON file may also be anywhere; it is read on the main thread, so it is
capped at 256 KB, and an error line names the mark and the field without quoting what the file
said. A text too long to fit even across the whole picture is cut at the edge and named in a
`[marks] text too long for <name>` line, which is the only thing that says so, since `[add]`
still answers `ok`. `docs/commands.md` has the format and the rest.
`&pins=<json file>` leaves the agent's comment pins, or answers on the person's pins, the same
way and in the same join (`AgentAdditions`, `docs/rules/pin-makers.md`). A list naming a pin the
screenshot does not hold answers `invalid-pins` before anything is written.
`&title=<text>` and `&description=<text>` say what the pushed image shows. Both go through one
type, `AgentTitle`. It makes each part one line and cuts it at a word to its limit, 60 and 140
characters. A cut logs an `[add] warning` line, and `[add]` still answers `ok`.
A push that names its session, onto a file with no drawing yet, records the fingerprint of the
drawing and of the picture file's size and date (`Agent.record(sentDrawing:on:)`). A published
reply does too. Reply reads it
to tell that the person changed nothing (`docs/rules/send.md`).
`Agent.record(title:on:)` writes the two parts as extended attributes beside the agent's name,
and `Agent.title(of:)` reads them back through the same `AgentTitle` check. Only the editor shows
them, above the frame (`AgentTitleView`, which only `AnnotationController` makes). The block
takes no press (`AgentTitleView.hitTest`). An image no agent pushed leaves it in the window, faded
out where the last title stood, which can be over the new frame. A label that took a press there
would pass drags to the editor only while the pointer stayed over it. The text
sits on the editor's blur with no background. Its left edge sits `ui.annotationCornerRadius` in
from the frame's, where the frame's top edge comes out of its rounded corner. It wraps at the
frame's right edge, or `ui.agentTitleMinWidth` wide when that is wider, never past the room's
right edge (`StackLayout.titleWrapWidth`). Its text keeps its size at any zoom. Its ink is white or
black, whichever has the higher contrast with the lightest or darkest part of the screen behind
it (`TitleInk.choose`). With Screen Recording that is read off the main thread at open and after
each zoom step. Without it, the ink follows the system appearance. `[annotate] title ink=… source=…`
logs which. No card, rendering, stitch or send draws it. An image with a title opens with room above the frame for it
(`StackLayout.annotationFrame`'s `above`). Its zoom room ends twice `ui.agentTitleGap` above the
title (`AgentTitleView.marginAbove`), so a zoom never pushes the title off screen or against the
menu bar. The title fades in over `ui.agentTitleFade` once the flight has
landed and its ink is known, whichever comes second (`TitleReveal`), and fades out on the
flight home (`TransitionLayer.Caption`). When the ink is still unknown 0.5 s after the landing
(`TitleReveal.inkWait`), the title shows in the appearance's ink, and the measured ink replaces
it when it answers. The wait is for data, not motion, so the motion scale does not shorten it.
`[annotate] title shown ink=… source=… waited=<ms>ms` logs how long each title waited after the
landing. `[state] annotator.title` is its frame, or null when there
is none or it has not shown yet, and `annotator.titleInk` its ink and where the ink came from.

The block above the frame starts with the sender's line: the agent's logo and the card's tab
words, "From <sender>", else "From Claude" (`AgentTitleView.Sender`). Every file an agent pushed
has it, so a file without a title shows the line alone, with the same room, ink, fade and flight
as a title. It is the subheadline text style in semibold at `ui.agentSenderSize`, in the
secondary label colour of the appearance that matches the ink (dark for white ink). The logo is
`ui.agentSenderLogoSize` square, `ui.agentSenderLogoGap` from the words, and the title sits
`ui.agentSenderGap` under the line. A name the session list gives after the editor opened changes
the words in place (`AnnotationController.refreshSender`): the line is there from the open, so the
block keeps its height and the frame does not move. `[state] annotator.sender` is the line's words,
or null for a file no agent pushed. The reply helper takes the same two as `--title` and `--description`, and the published
reply records them as `add` does. `docs/agent-title-2026-10-28.md` has the measurements.
