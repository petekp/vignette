# Live ink's pins

A live pin is a person's numbered comment on the live screen, on a point or on an area. Placing pins is
what holding live ink's chord is for (ADR 0043). The rest of live ink's rules, and which file owns which
part, are in `docs/live-ink.md`. The comment field's own rules are in `docs/live-ink-note.md`.

## Placing one

- A click drops a point pin, and a drag draws an area with its pin, by the rules of the editor's Comment
  tool (`LivePinPress`). A press is a drag once the pointer has gone further than `ui.dragDistance` from
  where it went down. The area shows from then on, above every window, and goes onto the window under its
  point as the button comes up. A drag whose area is under `ui.smallestRectangle` on its short side drops a
  point pin where the press began.
- The comment field opens on the pin at once, with the keys, while the chord is still held
  (`LiveInk.placePin`). Placing another keeps the words on the pin the field leaves, with or without any,
  and moves the field.
- What a click lands on decides what it does (`LiveInk.hit`). An unsent pin opens, from
  within `pinReach` (4 pt) of its teardrop or its area's outline, so the second click of a double click
  opens the pin the first one placed. A sent pin does nothing. The comment field takes the keys, and a reply does
  nothing. A teardrop past its window's edge takes the click where nothing covers it
  (`LiveWindows.windows(showingAt:)`).
- A click on an answer's circle, box or arrow, or on its label, makes it the person's own pin: an area
  round the shape, or a point at the arrow's head. An answer that marks two candidates asks which one, and
  this is how a click picks it. The answer's mark leaves the screen but stays the answer's
  (`LivePins.Taken`). It comes back if the pin goes before it is asked about.
- A pin that goes unsent gives its number back (`LivePins.nextNumber`). A sent pin's number is used again only
  once no other pin is on the screen, so the numbers in an answer stay true. Past
  `Pin.maxCount` a press beeps and places nothing.
- An unsent pin out of sight uses no number, so the first pin placed where no other shows is 1. When it comes back and
  another pin has its number by then, it takes the next one, and its digit fades over (`LiveInk.followPinsInSight`). The
  pins that stayed in sight keep theirs, and a sent pin's number never changes. The number of the pin being drawn is
  taken as the button goes down.
- Over an open menu the pin stays above the menu, and the field waits. The menu closes once the picture
  that shows it is taken, or after `revealLimit` (0.8 s), with the chord still held. The pin then moves onto
  the window under it and the field opens (`docs/live-ink-surfaces.md`). A click on a pin, or on the field,
  waits for the menu in the same way, because an open menu takes what is typed. A tooltip or a floating panel
  beside the pins does not hold the field back.
- Letting go of the chord gives presses back to the apps. The pins and the field stay as they are. With
  `liveInkSendWhenQuiet` on, pins whose words were all spoken are sent once listening ends
  (`docs/live-ink-note.md`).

## Return and sending

`LivePins` decides all of this as a pure value (`LivePinsTests`), and `LiveInk+Pins.swift` draws it.

| Key in the field | The pin has words | The pin has none |
| --- | --- | --- |
| Return | The field goes to the first pin without words. With none left, every pin is sent | The pin goes, and Undo brings back one that had words (`docs/live-ink-undo.md`). The field goes to the first pin without words, or else to the newest. Nothing is sent |
| ⌘Return | Every pin with words is sent, and the others go | The same, or as Return when no pin has words |

- The field's button says which it is: "Next ↩", "Send 3 ↩", or only "↩" for a lone pin.
- The pins sent together are one ask to Claude or Codex, or one card to a session. Each pin's words go on
  its mark as it is sent (`LivePin.words`). Until then they are in `LivePins` alone.
- An unsent pin out of sight waits: on a minimized window, on another Space, or with nothing of it to be seen, neither its teardrop
  nor its box, under other windows, its app's own sheets and lists among them, or past the edge of its window or of what the menu bar and the Dock leave of the screen (`LiveInk.waitingPins`). Return, ⌘Return and Esc pass over it, it is in
  no picture, and it keeps its words. One whose box shows is in sight though its teardrop does not, and so is the one the person is typing on. Which pins are covered is read from the window
  list ten times a second, and again at Return and as a press starts (`LiveWindows.lookForCovered`). A floating panel that fills
  the screen counts as clear.
- The menu bar icon counts the pins out of sight, and its menu lists them by number, each with its words, the window it is on and why it
  cannot be seen (`LiveInk+WaitingComments.swift`, `LiveWindows.whyHidden`). The number changes where `followPinsInSight` finds the pins away
  changed, so it is the count Return passes over. A pin without words is listed by its window's title.
- Choosing one brings its window forward (`LiveWindows.bringForward`), and the field opens on it once it is in sight and its app has the keys, or
  0.6 s after it is in sight (`openComingComment`). An app in front may not have taken the keys yet from a field open on another pin, and
  would take them from the chosen one. None of it sends or deletes a pin or changes its words:
  - A pin past an edge never changes its place. It is drawn at the nearest point of its window that shows for as long as its field is
    open (`LiveInk+PastEdge.swift`), and its field hangs from there. What it points at, its picture and its steps of Undo are those of its own
    place. It goes back there as the field closes or Return sends it, as soon as its window shows that place again, and as its window
    closes, with the field beside it. A drag or an arrow key that moves it meanwhile is a move like any other, from its own place to where it
    was put. Undo of a deletion there brings it back to its own place, unsent and out of sight.
  - A pin on no window is on another Space, and comes to the Space the person is on at once. macOS goes to no Space for it.
  - A pin that something still covers stays closed, and a notice says what it is behind. Under a panel over every app's windows, or a sheet of
    its own window, the notice comes at once, and under another window after 3 s (`LiveWindows.cover`).
  - When the person goes to another app meanwhile, the field stays closed without a notice.
  - While the stack or the annotator is up, no window is asked forward. Choosing the pin closes them the way a press outside does
    (`OutsideClick.leave`), and they have 1 s. On macOS 27 the press on the menu bar icon has closed them already.
  - Words still coming from speech go first, since they can send every pin in sight.
  - The field stays closed when the pin is not in sight within 3 s, when the stack or the annotator stays up, when another app came forward, and
    when a field by the pointer has words, which no pin would keep. A notice by the pointer then says why (`leaveComing`). It needs none when the
    field went to another pin meanwhile, a hold began or the pin is gone.
  - An app can close a window and keep it in memory, and then nothing brings it back. When the 3 s are over with that app in front,
    the chosen pin stays on the screen where it stood, as when a window is gone, and its field opens (`windowDidNotCome`). It stays there
    when the app shows that window again. The window's other pins wait on. macOS shows such a window on no Space and its app does not
    name it to Accessibility. One in the Dock is named, one on another Space or in full screen is on a Space, and a hidden app is not
    in front, so those pins stay with their windows and the notice says so. So they do when it cannot be told, as without the whole
    Accessibility permission (`LiveWindows.isClosedAndKept`).
  - Without the whole Accessibility permission macOS lets Vignette bring an app forward and not choose among its windows. So a window under
    another window of its own app stays there, and its pin waits on.
- Stopping an ask, with Esc or its ×, gives its pins back with their words, and the field opens on the newest
  (`LiveInk.takeBackPins`). A field up already, as when the × is clicked while typing, stays where it is
  (`LiveInk.fieldMayOpen`). Until the field opens on a pin that came back without it, the ask that goes as
  the person stops talking passes over that pin (`LiveInk.doneListening`).- An ask that fails gives its pins back too, and its failure hangs beside them. The field stays where it is and
  takes no keys, since the person may be typing elsewhere by then. A click on a pin opens it, and closing the
  failure leaves the pins.
- When a window closes or its display goes, an unsent pin with words stays where it stood on the screen, or the least
  way from there that brings it into sight, past the menu bar, the Dock and the screen's edge (`LiveInk.offsetIntoSight`).
  So does the pin the field is on, and a pin whose ask is under way, since the ask may
  give it back, and a pin whose final words are still on their way. The field keeps the keys if it had them. The window's other pins go.
- The picture sent shows the pins where they were as it was taken. One taken as a pin was placed is sent only
  while the pins' windows stand where they stood then. A picture that shows a menu is sent even after a window
  moved, with the pins' places from that moment (`LiveCapturedInk`). So is the picture of a window that has closed
  since, as long as the pins stayed where they stood, or only came out from under the Dock.
- A pin past its window's edge is sent with its words and the window as it is now, and the message says that the picture does not
  show the pin. A notice says so as the field opens there.
- Placing a pin reads the text of the page again. The reads run one at a time and off Swift's thread pool
  (`LivePacket.reading`).
- Return waits while a pin it would send, take away or go on to is still to get its final words from speech
  (`LiveInk.returnWaitsForWords`, `LivePins.reached`). Listening ends, and Return acts once the words are in, up to 2 s later for each hold still getting its words. The
  field stays as it is until then. Words the person typed are never waited for. The note by the pointer waits the same way.
  - A second Return changes nothing, and ⌘Return makes the one that waits a ⌘Return.
  - Typing takes it back, and so does the field going to another pin or closing. Esc takes it back and leaves the field open.
  - A new hold leaves it waiting until that hold places or opens a pin. The hold is heard for its next pin, or for the
    comment by the pointer once Return has gone. After Esc its words go on in the field.
  - A window that closes leaves the pins still owed words where they stood, and Return goes on waiting. Those that
    get no words go then, unless the field is on one.
  - With the field's pin out of sight as the words come, as on another Space, Return is taken back and the words stay.
- Return held down counts once. The field ignores its repeats. Once Return has sent or closed the field, a
  hotkey takes the repeats until the key comes up, so none reaches the app in front (`LiveHeldKey`).

## Drawing one

- A live pin is a `Mark` that carries a `LivePin`: its number and its place. The mark's rectangle is the
  area, or a point pin's teardrop. So a window moves it, fades it and hides it as it does any mark
  (`LiveWindows.translated`), and `LiveWindows.point(of:)` puts a point pin on the window under its tip. A
  mark never carries one into a drawing's file.
- Each pin has its own `LivePinLayer` in its mark's layer, so it fades, thinks and leaves alone. The
  teardrop and the area's outline are the editor's glass (`docs/rules/pin-gel.md`). Two pins that overlap
  stay two teardrops: live ink makes no clusters.
- The glass is kept in pieces (`PinGelPieces`, `docs/rules/pin-gel.md`).
- Its edge is chosen from the screen behind it (`InkBackdrop.brightness(around:reading:)`). It is chosen as
  the pin first shows, when the screen is read again, and when its window comes to rest
  (`LiveWindows.Tracked.moved`).
- A new pin's teardrop is the pointer's small marker, which leaves the pointer and grows (`PinLift`, `LiveInk+Marker.swift`).
  At the start of the first refresh after the press, the press's mark is drawn over the pointer's marker, and only then is the
  pointer set to its cross alone: the other way round, a frame can have no marker. The marker grows from the moment the press is a
  drag, or as a click comes up. It waits up to two refreshes for the window server to take the marker off the pointer.
- Its size, its turn and how far it is from its place each have a spring. The hand moves its place with no spring, so growing
  never lags behind a drag. What would make it jump, such as a thin box that becomes a point, is added to the distance.
  A step covers 1/60 s at most (`PinLift.longestStep`): opening the field can hold a frame up, and the marker would leap. At an
  edge of the screen it turns half round, and goes over the box, since the other way is past the edge.
- Every layer that draws a pin reads that pin's one `PinLift`, so its copy on a window looks the same while it takes over from the
  screen's overlay. A pin that moves later does not grow again.
- A press on an unsent pin or an answer's mark takes nothing off the pointer until it is a drag. A press before the Comment cursor
  shows finds no marker there, so the pin blooms out of its tip as a new one does in the editor. With Reduce Motion the pointer
  keeps its marker and the pin shows at its size.
- The thinking light moves inside the teardrop, not the area. When its ask is done, a flat green copy of the pin
  fades in over it, and both fade away.
