# Live ink: a sent note's pins on its card

Part of live ink (`docs/live-ink.md`). A note sent to a session leaves the window as a card
(`docs/live-ink-sessions.md`). Its pins fly to that card's top left corner and wait there until the
session is done. `docs/state-machines/live-ink-sent-pins.md` maps the states.

## On the card

- The pins of one note become one pin, in the pins' own glass, with its tip on the card's corner. It shows how many
  comments went. A note with one comment keeps that comment's number. The pin is a little larger the more it holds
  (`SentPinsFlight`).
- It is drawn over the card and its notice (`SentPinsCorner`), never into its picture, its drawing, Copy or Send.
- The thinking light moves round inside the pin while the session works. Core Animation runs it, so the light costs the main
  thread almost nothing. It goes out while the session waits on the person,
  and when Codex answers that nothing has the thread open: it comes back once the comment's turn starts.
- Only a turn that ended normally folds the pins back: the light spreads until the whole pin glows, and they go into the tip, as Fold back does in
  the Annotation Studio. They fold on the card that reports the result, the result card or the note's own. One card that
  answers several notes folds the pins of the first whose own card was not deleted, and the others' go. A card that
  left the corner without being deleted still owes its pins, and the card that reports brings them. When the turn ends with no
  result card, no card comes, and the pins of one that left the corner go (`dropSentPins`).
- A turn that failed, was stopped or was lost sight of puts the light out. The pins stay, and leave with the card
  however it goes (`StackModel.dropEndedPins`). A card that had left the corner and comes back to say so has them,
  unlit from its first frame (`endSentPins`). A reply that was cleared before it had a card puts the light out too
  (`ScreenshotRequests.Callbacks.replyCancelled`).
- The pins fade out while the pointer is on the card or cards are being selected, where the card's
  buttons and the selection circle are (`CardState.hidesPins`). A fade turns round from where it is. With only the keyboard on
  the card the pins stay and the circle does not come (`showsCircle`): the stack focuses its newest card as it opens, so a note's pins
  would go while its session works.
- They are kept by the card's file (`StackModel.sentPins`), so a card that leaves and comes back still has them, a
  renamed one too. They are in memory only: after a relaunch no card has any.

## Leaving the window

- The pins leave as soon as the card's picture and its drawing, which holds the words, are on disk (`LiveNoteCards.send`). The
  request is stored while they fly. A picture can leave out a pin, as one on another window, whose words are then only in the
  message: that comment leaves once its request is stored (`NoteCard.holdsEveryWord`). When it cannot be, the card goes and the pins fly back with their words
  (`LiveNoteCards.refuse`). Esc in that time takes the comment back (`docs/live-ink-esc.md`).
- Nothing slow runs on the main thread once the pins may leave. The request's files are written on a background queue
  (`ScreenshotRequests.storeAhead`) in a folder of its own, `requests/ahead`, which becomes the request's folder in one rename as that is
  stored. `docs/rules/send.md` has the rules. A request
  that is not stored has them removed (`discardAhead`). Those left by a launch that ended go at the next (`clearAhead`). They are never
  the only copy: when the card's drawing could not be written, the request is stored without them.
- When the writing is slow, the pins land first and wait on the card, which shows no sending notice yet. The grace starts once the request is
  stored, and until then Esc takes the comment back. The card's sending notice is built once, out of sight, when live ink turns on (`SendOverlay.warmUp`), since
  the first one takes about four refreshes.
- A quit while a note is on its way stores its request first (`LiveNoteCards.storeForQuit`), so the line goes with the other
  sends in their wait. When that fails, the card's file stays in the watch folder with its comments, and the log says it was not sent.
- The window is captured before anything moves, so no pin in the air is in the picture.
- The copies that fly are drawn while the person still writes (`LiveInk.standBy`, `SentPinsCopies`): on clear panels over the
  screens, all but clear, from 0.4 s after the field opens. Drawing them takes several refreshes, which would be a wait after
  Return. They are drawn again when a pin comes or goes, no display link runs once they are shown, and they go with the field. The
  request's id is made with them.
- Pins that were just sent have no thinking light on their window, or they would wait for it to fade (`LiveInk.pulsing`).

## The flight

- Each pin flies its own way from its own place on its window, along one curve with no turn back
  (`SentPinsPath`), unless it goes round the card. In number order, each is given a free side of the card's pin that is near its own direction and
  away from the sides of those just before it (`SentPinsMotion.sides`). Of a few curves to its side, each
  takes the one that stays clearest of the other pins, those that still wait at their own places too
  (`SentPinsFlight.keepClear`), since a pin with a higher number is drawn over one with a lower. Nothing is random: the same
  comments fly the same way.
- A pin that starts under the card goes round its left edge, and one that starts below and to the right of it goes over
  its top right corner. So it stays off the card's words, and it stays on the screen.
- They land in number order, and a pin near the card leaves later, so the flight of 12 takes little longer than the
  flight of one (`SentPinsTimes`), 1.1 s at most.
- A pin is fastest as it leaves and slows all the way to its landing (`SentPinsLeaving.Pace`, `ui.sentPinSpeed`).
- Some go round the card's corner before they land (`SentPinsMotion.circling`): in behind the card, out over its edge, and back down
  onto the corner. Only the first pin of a comment that was left near the card does (`ui.sentPinCirclesWithin`), so no two are behind it at once.
  Its place alone decides whether it does (`SentPinsLeaving.goesRound`, `ui.sentPinCircles`), so a send that is taken back goes back the same way. A pin that
  starts under the card or past it goes its own way round, as below. In live ink's demo none goes round.
- A pin that is behind the card is hidden there by a mask with a hole the shape of the card (`SentPinsCardMask`), as the panels are in front of the card's window. The pin comes
  to the front only where all of it is clear of the card. The mask is on only while the pin is near the card, since the mask's own outer edge would cut a pin that is farther off.
  The card slides away while a pin flies back behind it, so the mask goes with it, a refresh ahead (`Leaving`).
- A pin gathers before it leaves and stretches with its speed (`PinStretch`, which keeps its
  area). One that waits longer gathers for longer, so it never sits still and then jumps.
- The first pin lands on two springs that take it over from its curve with the speed it has (`SentPinsLanding`). Its tip's spring is
  the quicker one, so the tip swings ahead and touches the card's corner first. The body follows, goes a few points past its place and
  comes back. Both are measured from the card, so a card that moves takes the landing with it. The take-over is at a fixed share of the flight,
  the last moment from which the body stops without hurrying on. The springs are the tweak panel's "Landing on the card" rows
  (`ui.sentPinPull`, `sentPinBounce`, `sentPinReach`).
- The card gives as a pin touches it (`ThumbnailController.sentPinHits`): the pin's speed and its weight (`ui.sentPinWeight`) add speed to the springs a
  press of Shift moves (`docs/rules/stack.md`), once for each pin. The pins' tip follows those springs, a refresh ahead, so it stays on the
  corner (`sentPinsAhead`).
- The thinking light starts in the first pin just before its tip touches (`ui.sentPinLightLead`), on the same spring, and is
  a part of the flight's look (`SentPinsLook.light`). The panel shows it only while the session works on the comment, so a send that failed, waits or was
  taken back meanwhile stays unlit. The card's own copy runs its light out of sight from the start, so nothing changes in the frame it takes over.
- Each later pin joins the first as a drop does, and gives it a push from its side. As it comes close the two
  surfaces reach for each other, a neck forms, it is drawn in, and the pin on the card swells and settles
  (`SentPinsMelt`). They are one lit surface: the shader blends their outlines (`melted` in `InkGelSurface.h`).
- Each pin reaches for the pin on the card alone, and two that meet there blend. Farther out they pass in front of each other.
- With more than three pins, each comes smaller, joins quicker and goes in from another side than the last, so the
  pin on the card keeps its shape. With more than four, only the last sets off the swell.
- A pin's number fades before its surface reaches for the card's. The number on the card changes once: the first
  pin's own fades just before the last comes near, and the count fades in from then, so the pin is blank for 50 ms at most.
- In the shader the blended distance grows too slowly where surfaces meet, so `straightened` corrects it. Without that
  the rim widens into a white patch at the neck. Each place on the surface keeps the radius and the middle of
  the pin it belongs to, or a pin's whole rim lights up in the frame it begins to join. A pin that joins one with the thinking light
  keeps its own light for the same reason, until it is a part of it (`Melted.first`).
- Three pins that touch each other can close in a gap for a frame, a light speck inside the glass. `SentPinsGaps`
  makes the last one's neck narrower so the gap stays open, and fills it only where the pins themselves close it in:
  a filled gap is a lump for one frame.
- `SentPinsFlight.look(at:)` is the whole flight as a function of time, but for the handles and the light of a box that was selected, which go on with the
  springs they had (`SentPinsFlight.boxes`). Don't send plays it backwards from where it is, without them.
- The flight is drawn on a clear panel over each screen that passes every press through (`SentPinsPanel`). Vignette's own captures leave it out.
- The panels draw the flying copies all but clear, one more pin each refresh, since a gel's first drawing is the dear one. They also make two of the
  pictures the flight needs each refresh, or many pins would make the last of them in the air. The pictures of the pin on the card have room for the
  pins that melt into it from the start (`SentPinsLayer.makeRoom`).
- A pin is never missing for a frame, and never brightens for one. Two windows' commits can reach the display a refresh apart in either order, so the
  panel's copy and the card's cross in small steps (`CopyCrossing`), with strengths that together look close to one copy (`SentPinsCrossing`). A step that shows late costs
  about as much as any other.
- The two copies cross only while they lie on each other, or a late commit shows two pins side by side. So the card stands still, and the pins are less than a
  point from where they were two refreshes before (`SentPinsFlight.isAllButStill`). A busy Mac showed the panel two refreshes behind a card that a newer one pushed
  up, 23 pt away. Following the card more exactly does not cure that. Up to 0.75 pt from where the crossing began is no move (`SentPinsCrossing`): a card's
  spring ends with a last step of a pixel, and taking the pins whole at it flashed.
- A push that comes from the touch on waits until the card has the pins (`SentPinsHold`), and the copies then cross at double speed. A card that moves otherwise, as
  in a squeeze, a scroll or a delete, takes the pins whole at once. When a push began before the touch, the pins ride along on the panel
  a refresh or two behind the card, and cross once it stands still.
- From the window to the panel and back, and from the card when the send is taken back, the new copy shows first at its whole strength and the
  old one goes after it. Don't send can take the card away at once, so its copy has no time to cross.
- Every gel that moves in one refresh is drawn in one GPU submission (`SentPinsClock`, `PinGel.draw`). The main
  thread waits for each submission, and five of them missed frames.
- Once they have crossed the card draws the pins itself, so nothing can part the two however the card moves. Several pins are given to the card once
  the last has reached it and the card's window has room for all of them (`SentPinsCornerView.hasRoom`), or its edge would cut one that is still joining.
- Until then the pins fly to the card's corner as the screen draws it (`SentPinsCardPlace`), so a card that slides in, or that a newer one moves
  up, carries them with it. A spring that followed the card let the pins lead it and then trail it by 45 pt. When a newer card makes the stack's window taller, SwiftUI
  lays the cards out up to two refreshes later, and until then the corner reads as if it had moved by the whole height. `tipOnScreen` keeps its last answer meanwhile.
- Each pin's curve is planned on the first refresh in which the card has a place, and again if the window or the card moves
  before the pins leave. From then on only its ends move, with the window and the card (`SentPinsPath.moved`). Planned again on the way, a pin could take another route and jump. When the card has no place on the screen, as when it is
  deleted or opened in the editor, or shows its controls as the pins come near, they fade instead.
- With Reduce Motion or `ui.motion` 0 nothing flies. The pins fade out on the window as they fade in on the card (`SentPins.fadesInFrom`), and the card itself comes at once.

## Don't send

- The pins are back on their windows, unsent, with their words, those the picture leaves out too (`SentPinsTrips.leftOut`). None of
  these flies: they show where they were. When one of their numbers was used meanwhile, they all take
  new ones (`LivePins.restore`).
- The field opens on the newest one in sight, with its words and the caret after them, as when the × stops an ask
  (`LiveInk.openFieldOnPutBack`). It waits until the pins have landed: showing it takes about 20 ms, which would drop
  frames of their flight. It also waits until the stack and the annotator are gone. Until it opens, keys go to the app in front.
- It does not open when the person has pressed or gone elsewhere since, nor while another comment or a Reply is being
  written (`LiveInk.fieldMayOpen`). The pins then stay, and Esc passes over them (`docs/live-ink-esc.md`).
- Esc is live ink's from Don't send on, wherever the pointer is, as it is after a release: the first closes the field, and
  the pins stay, since they have words.
- Pins that have not left their windows yet stay there and are unsent a moment later, once the flying copies can cover the
  change: put back at once, they were gone for a frame and grew again.
- They fly to where their windows are now. A window that is out of sight has them when it shows again.
- The ask holds the pins until the send's grace is over (`SentPinsTrip.release`).
- Deleting the note's card while its send waits is Don't send too (`FolderWrites.Callbacks.cancelHeld`). The note's file is
  deleted with it, not moved to the Trash, so Undo of that delete has nothing to put back: the comments are on their windows.
- The file is deleted only when every comment on the card goes back (`SentPinsTrips.turnBack`). Otherwise it can hold the only copy
  of the words, as for words sent with no pin, or live ink turned off during the wait. The file then goes to the Trash as a deleted card's does, by Don't send and by deleting the card, and Undo
  brings it back (`LiveNoteCards.cancelled`). An ask stopped with Esc or its × before its pins left makes no such file:
  what happens to its words is in `docs/live-ink-esc.md`.

ADR 0023 still holds: the note leaves the window as a card, and the card, not the window, says what happened.
