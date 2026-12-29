# The add command and the agent title

`add` is the exception to the `file=` rule in `docs/rules/driving-the-app.md`.
`add?file=` copies an image in from anywhere and the watcher then reports it like a capture,
minus the copy and annotate toggles (`&annotate` opens the editor; `FolderWrites.add`). `&agent=<name>` says which
agent is pushing it: the name is recorded on the copy as the `com.petepetrash.vignette.agent`
extended attribute (`Agent.swift`, `xattr -l` shows it) and the card gets a white "From <Name>" tab
with the vendor's logo when `Resources/agents/<name>.svg`, or `<name>.png` for a mark that exists
only as a picture, has one (`Agent.logo(for:)`).
The name in the tab is the session's when it is known: "From vignette", else "From Claude". The
session's name is the sender, recorded as `com.petepetrash.vignette.sender` (`Agent.record(sender:on:)`).
`&from=<name>` gives it, and otherwise the session list does (`SessionListing.senderName`). A logo
that is a single black shape, like Codex's, is listed in `Agent.oneColourLogos` and drawn in the
colour of the text beside it.
The tab sits in the card's top-right corner, `CardView.buttonPad` in from its edges, and never
reaches past the card (`AgentBadge.swift`). Flights, the drag image and a stitch's converge never draw
the tab: it fades out as the card leaves its slot and fades in, in the shape that card's slot
calls for, as it lands.
The same tab says a card was sent (`CardTab`, `Card.Sent`): "Sent to <title>" with the client's
logo on a person's screenshot, and "From <Name> · Replied" on an agent's card sent back to the
session it came from. An agent's card sent to any other session keeps its "From <Name>" tab. The
send is the `com.petepetrash.vignette.sent` attribute (`Agent.record(sent:on:)`), which `docs/rules/send.md` says when it is written. Replied compares the send's client and id with
`ScreenshotRequests.origin(of:)`, not `Agent.origin(of:)`: a published reply's file has no session
attribute, and its origin is its request. The editor shows no tab.
`&session=<id>` names the agent session pushing it. With `agent=claude` it is a Claude Code
session, recorded beside the name as `com.petepetrash.vignette.session`. With `agent=codex` it is
a Codex thread, recorded as `com.petepetrash.vignette.thread`, the attribute live ink uses for
one. With `agent=antigravity` it is an Antigravity conversation, from the agent's
`ANTIGRAVITY_CONVERSATION_ID`, recorded as `com.petepetrash.vignette.conversation`. The card's bar is then Reply and goes back there. `Agent.record(agent:origin:on:)` is the one
writer of the name and those attributes.
A file already in the folder that has no agent attribute is the person's own screenshot, and `add`
refuses it with `unsupported-type`, naming `vignette://show` (`FolderWrites.add`, ADR 0031).
`ScreenshotRequests.origin(of:)` is the one reader: a reply's request, else the file's
attributes (`Agent.origin(of:)`).
The skill's push helper, `skills/vignette/scripts/push`, writes `add` and `show` for an agent. It
takes `--agent` and the push's fields as options, and adds `session=` from that agent's own
variable: `CLAUDE_CODE_SESSION_ID`, `CODEX_THREAD_ID` or `ANTIGRAVITY_CONVERSATION_ID`. When the variable is empty
or not a UUID it opens nothing and exits 1, so a push never leaves its session out unnoticed.
`AgentPlugin.stage` writes the copy's app and URL scheme into its
`app=` and `scheme=` lines, so a fork's or test copy's helper reaches that copy. The repo's copy
leaves both empty, and opens `vignette://` with a bare `open`.
`&marks=<json or file>` pushes the agent's own annotations with the image: they join the
screenshot's drawing before the card appears (`Drawings.add`), and the command answers once that
drawing is written. A JSON file may be anywhere; it is read on the main thread, so it is
capped at 256 KB, and an error line names the mark and the field without quoting what the file
said. `docs/commands.md` has the format and the rest.
`&pins=<json or file>` leaves the agent's comment pins, or answers on the person's pins, the same
way and in the same join (`AgentAdditions`, `docs/rules/pin-makers.md`).
`&title=<text>` and `&description=<text>` say what the pushed image shows. Both go through one
type, `AgentTitle`. It makes each part one line and cuts it at a word to its limit.
`Agent.record(title:on:)` writes the two parts as extended attributes beside the agent's name,
and `Agent.title(of:)` reads them back through the same `AgentTitle` check. Only the editor shows
them, above the frame (`AgentTitleView`, which only `AnnotationController` makes). An image with a
title opens with room above the frame for it (`StackLayout.annotationFrame`). The title fades in
once the flight has landed and its ink is known (`TitleReveal`), and fades out on the flight home
(`TransitionLayer.Caption`). `[state] annotator.title` is the title's frame, or null when there
is none or it has not shown yet, and `annotator.titleInk` its ink and where the ink came from. `[state] annotator.sender` is the sender line's words,
or null for a file no agent pushed. The reply helper takes the title and the description as `--title` and `--description`, and the published
reply records them as `add` does. A picture that was sent has a line about it in the same block (`docs/rules/sent-line.md`).
