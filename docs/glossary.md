# Vignette glossary

The words Vignette uses for its screenshots, its drawings and the agents it talks to, and the
words it avoids. Labels a person reads say "draw"; identifiers, URL commands, log tags and
settings keys say "annotate". Both name the same act.

## Screenshots and the corner

**Screenshot**:
An image in the screenshots folder, whether macOS saved it from a capture or an agent added it.
_Avoid_: Capture when an agent added it, shot in anything a person reads

**Screenshot key**:
A screenshot's path as the screenshots folder spells it. Every store that keeps something about a screenshot is keyed by it, and a rename inside the folder moves the key. Code only.
_Avoid_: Path, file name

**Screen recording**:
A movie macOS saved to the screenshots folder. It appears as a card but is never drawn on.
_Avoid_: Video

**Screenshots folder**:
The folder macOS saves screenshots in. Vignette watches it and follows macOS when it changes.
_Avoid_: Watch folder in anything a person reads, save location

**Card**:
One screenshot or screen recording as it appears in the corner or the recent stack.
_Avoid_: Thumbnail when the recent stack is meant, tile

**Lone thumbnail**:
A card that comes up in the corner after a screenshot arrives, and leaves after a few seconds.
_Avoid_: Toast, preview, popup

**Recent stack**:
The column of the newest cards that the shortcut opens, and that stays until it is dismissed. Lone
thumbnails become a recent stack of their own cards when a person selects one, or presses Esc in
the editor and the picture comes back to other cards in the corner.
_Avoid_: Gallery, history, list

**Keyed**:
Holding the keys: the recent stack is keyed when keys pressed reach it rather than the app the
person was in. Only the recent stack is ever keyed, and never while a card is in the editor. Lone
thumbnails are never keyed, so a card that arrives on its own never takes a key from the app the
person is typing in.
_Avoid_: Focused, active

**Selection**:
The cards a person has picked in the recent stack, in the order they picked them. Every action
receives the cards in that order.

**Focused card**:
The one card a key acts on when nothing is selected.
_Avoid_: Active card, current card

**Action**:
Something a person can do to the selected or focused cards, such as Copy, Draw, Stitch or Delete.
_Avoid_: Command when a person reads it

**Stitch**:
One new screenshot made from several, laid out for a model to read, with each piece's number on it.
_Avoid_: Merge, collage, combine

**Notice**:
What a card says after something happened to it: Copied, Not copied, Not saved, or where a send
went and how it went. A card shows one notice at a time.
_Avoid_: Mark, toast, badge

**Shown card**:
A card an agent pointed the person at with `vignette://show`. It wears a notice that says which
agent showed it, with the agent's line, until it leaves the corner, opens in the annotator or is
shown again. Its *shown state* is what Vignette keeps about that: the agent, the session, the line
and when, in memory only.
_Avoid_: Highlighted, spotlighted, pinned (a pin is a point on a drawing)

**Tab**:
The white capsule in a card's top-right corner. It says which agent session the card is from, by the
session's name when Vignette knows it and by the agent's otherwise, which session
the screenshot was last sent to, or that an agent's card was replied to. It stays on the card, unlike
a notice.
_Avoid_: Coin, sticker

**Sent line**:
The quiet line above a picture in the annotator that says which session its message went to, when, and
the words. A press puts the words back in the message field.
_Avoid_: Receipt, history (undo has one)

## Drawing

**Draw**:
To open a screenshot in the annotator and mark it up.
_Avoid_: Annotate, edit, mark up in anything a person reads

**Annotator**:
The window a screenshot is drawn on in, with its frame, its toolbar and its zoom.
_Avoid_: Editor window, canvas

**Editor**:
The drawing surface inside the annotator: its tools, its marks and its undo history.
_Avoid_: Canvas

**Drawing**:
All the marks and pins on one screenshot. It is kept apart from the screenshot, which is never
changed.
_Avoid_: Annotation, layer, overlay

**Live ink**:
Pinning comments on the screen, over any app, while a pair of modifiers is held, Control and Option
unless another pair is picked: the chord. While
it is held the screen is inking: a click places a pin, and a drag draws an area with its pin. Its pins and an
answer's marks belong to no screenshot and are no drawing. One placed on a window moves with it and goes when it
closes. One on no window stays where it was placed. A pin sent to an agent session goes into its note card.
_Avoid_: Live annotation, screen drawing

**Sent pins**:
The pins of a sent note on the corner of its card, joined into one pin that says how many comments went.
They wait there until the session is done, then fold back.

**Note card**:
The card a live ink note sent to an agent session becomes: the window without the pins, in the
screenshots folder, with the pins and their comments as its drawing.

**Result card**:
The card from an agent session that answers one or more note cards: the window captured again, when
the session sends an answer or when its turn ends with the window changed under the pins. The
session's answer is drawn on it when it gave one. One turn that answers several note
cards on a window makes one result card.

**Responder**:
An agent Vignette keeps running to answer live ink on the screen: a `claude` process on the person's
own Claude Code, or a `codex app-server` on a Codex home of Vignette's own. Each has none of the
person's settings and no tools, and sees only what an ask sends. A responder is not an agent
session: nothing lists it, and it cannot be sent a drawing.
_Avoid_: Live agent, assistant

**Ask**:
One question from live ink: a picture of the windows the pins are on, their text, and the pins with
their words. Pins sent together are one ask. A follow-up is an ask with no new pin.

**Mark**:
One shape or note in a drawing, or on the screen with live ink, drawn by a person or an agent. Its
colour says which.
_Avoid_: Annotation, shape when a note is included

**Note**:
A mark that holds words, drawn as a tag. An agent's note carries a badge naming the agent.
_Avoid_: Text box, label, comment

**Pin**:
A numbered place on a screenshot, or on the screen with live ink, a point or an area, that holds one or more comments. On the
picture it shows as a teardrop whose tip marks the place. A person's is live ink's blue and holds its
number. An agent's is the agent's brand colour, and on screen holds its logo in place of the number. A pin on a screenshot is part of the drawing and is not a mark. On the live
screen a pin is held as a mark, and becomes a pin in a drawing when its note is sent to a session.
_Avoid_: Badge, marker, comment

**Comment**:
The words one person or one agent wrote on a pin. A pin's comments are kept in the order they were
written. Words drawn on the picture are a note, never a comment.

**Shared pin**:
A pin the agent is in: an agent commented on it, or a line took one of its comments to a session.
A comment the person posts on it goes to the session as they post it. It can still hold drafts, written
before a tagged comment shared it, which wait for Send or Reply.

**Draft pin**:
A pin no agent is in yet. Its comments are drafts that wait for Send or Reply, unless one tags the
session on the bar with an @ at its start or end, or with its name, as in `@tw-fade` or `@Claude`. That
sends that comment alone to that session at once, and makes the pin a shared pin.

**Pin number**:
The number a pin shows, from 1. A deleted pin's number is never given to another pin on that
screenshot while its drawing file exists.

**Cluster**:
Pins too close to tell apart at the current zoom, drawn as one teardrop widened to name them, such
as "3 · 4".

**Rendering**:
A screenshot with its drawing drawn into it, as one image. Copy, Send and a drag carry it.
_Avoid_: Export, annotated image, flattened image

**Annotation run**:
The time from a screenshot opening in the annotator until the annotator closes with nothing after
it. Drawing a list of screenshots is one run, which opens them in turn.
_Avoid_: Session

**Opening**:
One screenshot's time in the annotator, from its flight out until its card comes home. The same
screenshot closed and drawn again is a new opening. A run of a list is one opening per screenshot.
_Avoid_: Session, generation

**Queue**:
The screenshots waiting in an annotation run, in the order they will open.

**Flight**:
A card's image travelling between its place in the corner and the annotator, standing in for both
until it lands.
_Avoid_: Transition, animation

## Agents

**Agent client**:
The software running an agent conversation, such as Claude Code, Codex or Antigravity. It is distinct from the
model vendor and from the terminal displaying it.
_Avoid_: Provider when it could mean both an agent client and a terminal host

**Agent session**:
One conversation with an agent, including the context it has built up. Showing it in another
window does not make it a different conversation.
_Avoid_: Session without qualification, pane, tab, thread when Claude Code is included

**Antigravity conversation**:
An agent session in Google's Antigravity app, addressed by its conversation id. Antigravity's own
word is conversation, so Vignette's words for it say conversation, never thread or chat.
_Avoid_: Antigravity session, thread

**Hub file**:
The file the Antigravity app writes, `~/.gemini/antigravity/daemon/hub_<port>.json`, naming the
port and token of its language server. It is the only way in from outside the app, and Google has not
documented it for other apps (ADR 0036).

**Terminal host**:
The application or multiplexer holding terminal panes, such as the Herdr app. A pane can show different
agent sessions over time, so a pane is never a destination.

**Agent plugin**:
What Vignette installs into an agent client so the agent knows Vignette's commands and, for
Claude Code, receives what Send sends.
_Avoid_: Skill when the whole plugin is meant, extension

**Decision**:
A question an agent asks about its card, with the options the person picks from. The editor shows
it in the rail beside the picture, and Send carries the pick with the person's words and drawing
(ADR 0039).
_Avoid_: Poll, choice when the whole question is meant, action

**Option**:
One answer a decision offers, with its title, the part of the picture it is about (its area) and
the agent's marks it links. Pointing at an option lights its area. The person stages an option,
then sends it.
_Avoid_: Choice, button

**Decision rail**:
The panel beside the picture of a card with a decision: the question, its options or the answer already
given, the message field and Send.
_Avoid_: Sidebar, drawer, decision panel

**Destination**:
The agent session a person means to send a screenshot to. Its display name helps the person
choose it but is not its identity.
_Avoid_: Target

**Destination choice**:
Vignette's pick of the session Send or a live ink note starts on, before the person picks one, and
the order Send's menu lists the sessions in. A note can also start on a responder, which is not a
destination. `docs/live-ink-sessions.md` holds a note's order.
_Avoid_: Default target

**Kept pick**:
A session the person picked in Send's menu and then sent to. Send starts on it before every other
rule except the image's unsent pick and its last session, for 10 minutes after each send to it. It is a destination
choice, kept in memory only.
_Avoid_: Sticky target, last sent

**Unsent pick**:
The session the person picked by hand for one screenshot's words, while no send of it has arrived:
after Don't send, a failed delivery, or one that may not have arrived. Send starts on it before
every other rule. It is kept in the screenshot request, so each screenshot has its own.
_Avoid_: Kept pick, which is one for every screenshot

**Send**:
To hand a rendering, and an optional message, to a destination as a screenshot request.

**Grace period**:
The seconds between pressing Send and the line reaching the session (`ui.sendGraceSeconds`). A
send in it is in its grace period and can still be cancelled with Don't send. Once the grace
period ends the line is released to the session, and a cancel no longer takes it back.

**Don't send**:
The button on a card, and `vignette://unsend`, that take back a send. A send still in its grace
period is cancelled: the request is cleared and nothing reaches the session. A line already in a
Codex thread's queue is taken out of it. In code and logs the same act is `cancelled`
(`SendGrace.Event.cancelled`, `[send] cancelled`); `unsend` is only the URL and action id.
_Avoid_: Cancel or undo send in anything a person reads

**Reply**:
To send to the agent session a card came from, which the card names.
_Avoid_: Respond, answer

**Screenshot request**:
One sent rendering and its message, addressed to one destination.

**Screenshot reply**:
What answers one screenshot request: an image, agent marks, comments on pins, or a live ink
answer, with at least one of them. One request may have several replies.

**Reply ticket**:
Permission to submit replies to one screenshot request. Holding it does not show which agent
process produced a reply.

**Accepted reply**:
A screenshot reply whose every byte Vignette holds. It is not yet a card.

**Published reply**:
An accepted reply that has become a card.

**Agent push**:
A screenshot an agent adds to the screenshots folder through Vignette, with optional marks. Its
card says which agent sent it.
_Avoid_: Upload, import

**Agent title**:
What an agent says its screenshot shows: a title, and a description under it. The editor shows it
above the image. It is not part of the drawing.
_Avoid_: Caption, header, label
