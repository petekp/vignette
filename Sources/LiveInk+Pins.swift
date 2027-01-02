import AppKit

// MARK: Placing pins

extension LiveInk {
    /// The press under way, and the pin its area becomes.
    struct Press {
        var press: LivePinPress
        let id = UUID()
        /// Taken as the button goes down, so it stays the same all through a drag.
        let number: Int?
        var marker = PressMarker.onPointer
    }

    /// What the pointer did while inking, on any screen. `press` is a press's number when the pointer's tap took it.
    func pointerActed(_ input: LiveInkOverlay.Input, press number: Int? = nil) {
        switch input {
        case .moved(let point):
            if press == nil { hover(at: point) }
        case .pressed(let point):
            keysWait(for: number)
            // Keys of the press before, given back, may have ended the hold.
            if isInking { pressed(at: point) }
        case .dragged(let point):
            dragged(to: point)
        case .released(let point):
            dragged(to: point)
            released()
            if releaseWatch != nil { finishInking() }
        }
    }

    /// A press on the sessions an `@` lists picks one, one on the comment field gives it the keys, and one on a
    /// reply does nothing. Any other starts a pin.
    func pressed(at point: CGPoint) {
        // The release of the press before never came.
        if press != nil { released() }
        menuLook = LiveMenus.Look()
        let pointerHasMarker = cursor.isHeld
        showCursorForChord(forPress: true)
        if note?.pressList(at: point) == true {
            holdUsesNote = true
            return
        }
        if let note, note.isShown, note.globalFrame?.contains(point) == true {
            holdUsesNote = true
            let menus = windowsToAwait()
            guard !menus.isEmpty || menusWaiting != nil else { return note.takeKeys() }
            keepWords()
            pins.open(notePlace?.anchor ?? pins.open)
            openNoteOnceClosed(menus)
            return
        }
        guard !shownReplies().values.contains(where: { $0.note.contains(point) }) else { return }
        noteMayMove(from: point)
        prepareResponder()
        turnedAt = Date()
        windows.lookForCovered()
        press = Press(press: LivePinPress(at: point), number: pins.nextNumber(waiting: pinsAway))
        readyMarker(pointerHasIt: pointerHasMarker)
    }

    func dragged(to point: CGPoint) {
        guard var press else { return }
        press.press.move(to: point, dragDistance: Settings.shared.data.ui.dragDistance)
        self.press = press
        noteMayMove(from: point)
        if press.press.isDrag { haveMarker() }
        if let area = press.press.area { show(press, at: area) }
    }

    /// The button came up: a click opens the pin or picks the answer's mark it is on, or drops a pin, and
    /// a drag's area becomes its pin's.
    @discardableResult
    func released() -> Outcome {
        guard let press else { return .nothing }
        let start = press.press.start, placesPin = press.press.isDrag || PinLift.of(press.id) != nil
        let clicked = placesPin ? nil : hit(at: start)
        let place = press.press.placed(smallest: Settings.shared.data.ui.smallestRectangle)
        if clicked == nil { sendMarker(to: place) }
        self.press = nil
        hover(at: nil)
        let outcome = clicked.map { click($0, at: start) } ?? placePin(press.id, number: press.number, at: place)
        Log.write("[live-ink] \(outcome.description) marks=\(marks.count)")
        return outcome
    }

    /// Reads `points`, in global top-left points, as a press, its drags and its release on the active Space,
    /// as the debug command does, whether the stack or the annotator is up or not.
    @discardableResult
    func take(_ points: [CGPoint]) -> Outcome {
        guard let first = points.first else { return .nothing }
        _ = activeSurfaces()
        pressed(at: first)
        points.dropFirst().forEach(dragged(to:))
        let outcome = released()
        closeEmpty(fade: LiveMarksLayer.removalFade)
        return outcome
    }

    /// Drops the press under way, and the area it was drawing.
    func cancelPress() {
        guard let press else { return }
        self.press = nil
        if press.marker == .onScreen { cursor.marker.wait(until: CACurrentMediaTime() + LiveMarksLayer.removalFade) }
        PinLift.drop(press.id)
        veil.lift(from: [press.id], because: "the press was cut short")
        for surface in surfaces where surface.marks.contains(where: { $0.id == press.id }) {
            surface.marks.removeAll { $0.id == press.id }
            draw(surface)
        }
    }

    private func click(_ hit: Hit, at point: CGPoint) -> Outcome {
        switch hit {
        case .unsent(let entry):
            openField(on: entry.id, turnedAt: turnedAt)
            return .opened(entry.number)
        case .sent: return .nothing
        case .answer(let mark): return pick(mark, at: point)
        }
    }

    /// Draws the pin of the press under way, above every window. It goes onto the window under it once the
    /// button is up. Only the screens it is on are drawn again, since this runs for every move.
    func show(_ press: Press, at place: Pin.Place) {
        let id = press.id
        guard let number = press.number else { return }
        let among = inking.isEmpty ? activeSurfaces() : inking
        let drawing = among.filter { $0.marks.contains { $0.id == id } }
        if drawing.isEmpty {
            hover(at: nil)
            drawingOn.insert(id)
        }
        drawing.forEach { $0.marks.removeAll { $0.id == id } }
        let mark = pinMark(id, number: number, at: place)
        moveMarker(of: press, to: mark)
        guard let home = home(of: mark, among: among) else { return }
        add(mark, on: home, among: among, markStyle: Settings.shared.data.ui.markStyle)
        for surface in among where surface.marks.contains(where: { $0.id == id }) || drawing.contains(where: { $0 === surface }) { draw(surface) }
        drawingOn.remove(id)
        if case .area = place { showVeil(round: mark, placed: false) }
    }

    func pinMark(_ id: Mark.ID, number: Int, at place: Pin.Place) -> Mark {
        let markStyle = Settings.shared.data.ui.markStyle
        let tip = switch place {
        case .point(let point): point
        case .area(let frame, let corner): corner.point(of: frame)
        }
        let screen = StateReport.screenFrames.first { $0.contains(tip) } ?? StateReport.screenFrames.first ?? .zero
        return Mark(id: id, LivePin(number: number, at: place, on: screen, markStyle: markStyle), markStyle: markStyle)
    }

    /// Drops the next pin at `place`, on the window under it, and opens the comment field on it. The field
    /// it leaves keeps its words. Over an open menu the pin stays on the screen's surface, above the menu,
    /// and the field waits until the menu has closed.
    @discardableResult
    func placePin(_ id: Mark.ID = UUID(), number: Int? = nil, at place: Pin.Place, taking taken: LivePins.Taken? = nil) -> Outcome {
        guard let number = number ?? pins.nextNumber(waiting: pinsAway) else {
            NSSound.beep()
            return .nothing
        }
        let list = WindowList.onScreen()
        windows.listAtRelease = list
        defer { windows.listAtRelease = nil }
        keepWords()
        let mark = pinMark(id, number: number, at: place)
        let among = inking.isEmpty ? activeSurfaces() : inking
        let overApps = LiveMenus.windowsOverApps(in: list)
        pins.place(id, number: number, taking: taken, waiting: pinsAway)
        _ = asks.reduce(.drew(id))
        let isDrawn = surfaces.contains { $0.marks.contains { $0.id == id } }
        if !isDrawn { drawingOn.insert(id) }
        surfaces.forEach { $0.marks.removeAll { $0.id == id } }
        let target = taken?.window.flatMap(windows.target(id:)) ?? windows.target(under: LiveWindows.point(of: mark), among: list)
        let isOverMenu = overApps.contains { window in mark.shapeExtent.map(window.frame.intersects) == true }
        if isOverMenu {
            overMenus.insert(id)
            pinsAfterMenus[id] = target?.id
        }
        if let target, !isOverMenu {
            // The area was drawn on the screen's surface.
            if isDrawn { handOff([(mark, target)]) } else { windows.pin(mark, to: target) }
        } else if let home = home(of: mark, among: among) {
            add(mark, on: home, among: among, markStyle: Settings.shared.data.ui.markStyle)
        }
        if let taken { takeOff([taken.mark.id]) }
        holdUsesNote = true
        showMarks()
        prefetch(at: mark.livePin?.tip ?? LiveWindows.point(of: mark), showingMenu: !overMenus.isEmpty)
        moveFieldToPin(past: windowsToAwait(among: overApps))
        listenForNextPin()
        showVeil(round: mark, placed: true)
        windows.hasJustPlaced = true
        readyOverlay(after: 0.7)
        if case .area = place { return .placed(.area) }
        return .placed(.point)
    }

    /// The windows on the screen: as a pin was placed, while it is being placed.
    var windowList: [[String: Any]] { windows.listAtRelease ?? WindowList.onScreen() }

    /// The field goes to `pins.open` with the keys, once `menus` have closed: an open menu would take them.
    private func moveFieldToPin(past menus: [LiveMenus.Window]) {
        guard menus.isEmpty else { return openNoteOnceClosed(menus) }
        menusWaiting = nil
        menusStayOpen = false
        pinOverMenus()
        showNote()
    }

    // MARK: Clicking an answer's mark

    /// Makes an answer's loop, box or arrow the person's own pin, so the next ask is about what it points
    /// at. An answer that loops two candidates asks which one, and a click picks it. The answer's mark
    /// leaves the screen and stays the answer's, so it can come back if the pin goes unsent.
    private func pick(_ mark: Mark, at point: CGPoint) -> Outcome {
        let extent = mark.shapeExtent ?? .zero
        let place: Pin.Place = if case .arrow(let arrow) = mark.geometry { .point(arrow.end) } else {
            .area(extent, tip: Pin.Corner(from: CGPoint(x: extent.midX, y: extent.midY), to: point))
        }
        guard case .placed = placePin(at: place, taking: LivePins.Taken(mark: mark, window: windows.window(of: mark.id))) else { return .nothing }
        return .picked(mark.kind)
    }

    /// Puts an answer's mark a pin took back on its window, or on the surface under it.
    private func putBack(_ taken: LivePins.Taken) {
        let mark = taken.mark
        drawingOn.insert(mark.id)
        if let window = taken.window, let target = windows.target(id: window) { return windows.pin(mark, to: target) }
        let among = inking.isEmpty ? activeSurfaces() : inking
        if let home = home(of: mark, among: among) { add(mark, on: home, among: among, markStyle: Settings.shared.data.ui.markStyle) }
    }

    /// Shows an answer's mark in the person's colour while a click where the pointer is would make it theirs.
    func hover(at point: CGPoint?) {
        if let point { noteMayMove(from: point) }
        var next: Mark.ID?
        if let point, marks.contains(where: \.agent), case .answer(let mark) = hit(at: point) { next = mark.id }
        guard next != preview else { return }
        preview = next
        surfaces.forEach { $0.overlay.preview(next) }
        windows.preview(next)
    }

    // MARK: Return, and pins that go

    /// The unsent pins Esc takes once the field is closed: those in sight without words.
    var pinsEscTakes: Set<Mark.ID> { Set(pins.takenByEsc(waiting: waitingPins).map(\.id)) }

    /// The field goes to an unsent pin the person pressed on, with its words and the keys. A press that landed on the pin
    /// shows that they see it, whatever `LiveWindows.covered` says, so only one that is not on the screen is refused.
    /// Answers whether the field went there.
    @discardableResult
    func openField(on id: Mark.ID, turnedAt: Date = Date()) -> Bool {
        guard marksInSight.contains(id) else {
            Log.write("[live-ink] no field on pin \(pins.entry(id)?.number ?? 0): it is not on the screen")
            return false
        }
        keepWords()
        pins.open(id)
        self.turnedAt = turnedAt
        holdUsesNote = true
        moveFieldToPin(past: windowsToAwait())
        listenForNextPin()
        return true
    }

    /// Keeps the field's words on its pin.
    func keepWords() {
        guard let note, let id = notePlace?.anchor else { return }
        note.search.leavePickingNamed()
        pins.write(note.content.field.stringValue, on: id)
    }

    /// Return in the field, or ⌘Return with `command`. With no pin, the note asks about the window
    /// under the pointer.
    func pressReturn(command: Bool) {
        guard let note else { return }
        guard let open = pins.open else {
            guard !returnWaitsForWords(command: command) else { return }
            heldKey.swallow(LiveHeldKey.returns)
            return note.send()
        }
        // The field has not moved to the newest pin yet: a menu is closing.
        guard notePlace?.anchor == open else { return }
        settleBoxes()
        // A Return that waited for the hand to let go went first.
        guard pins.open == open else { return }
        keepWords()
        windows.lookForCovered()
        guard !returnWaitsForWords(command: command) else { return }
        turnedAt = Date()
        take(command ? pins.pressCommandReturn(waiting: waitingPins) : pins.pressReturn(waiting: waitingPins))
    }

    private func take(_ turn: LivePins.Turn) {
        follow(turn.step)
        drop(turn.removed)
    }

    /// Sends every pin but `passedOver`, as the person stopped talking.
    func sendSaidPins(passingOver passedOver: Set<Mark.ID>) {
        settleBoxes()
        take(pins.pressCommandReturn(waiting: passedOver))
    }

    private func follow(_ step: LivePins.Step) {
        switch step {
        case .open:
            showNote()
        case .close:
            heldKey.swallow(LiveHeldKey.returns)
            closeNote()
        case .send(let ids):
            heldKey.swallow(LiveHeldKey.returns)
            stamp(ids)
            note?.send(pins.quote(ids))
        }
    }

    /// Puts `words` on the open pin, or the newest unsent one, and sends as ⌘Return does, as the debug command
    /// does. Without words, or with no unsent pin, asks again about the pins asked about last.
    func askAsCommand(_ words: String, to agent: AgentClient,
                      sendingTo session: (destination: AgentDestination, title: String)? = nil) -> Result<Void, LiveResponder.Failure> {
        settleBoxes()
        keepWords()
        windows.lookForCovered()
        let waiting = waitingPins
        guard let id = pins.open ?? pins.unsent.last(where: { !waiting.contains($0.id) })?.id, !words.isEmpty else { return ask(words, to: agent, sendingTo: session) }
        pins.open(id)
        pins.type(words, on: id)
        let turn = pins.pressCommandReturn(waiting: waitingPins)
        guard case .send(let ids) = turn.step else { return .success(()) }
        stamp(ids)
        defer { drop(turn.removed) }
        return ask(pins.quote(ids), to: agent, sendingTo: session)
    }

    /// Writes each pin's words on its mark, which the packet, the card and the message read.
    private func stamp(_ ids: [Mark.ID]) {
        for entry in pins.sent where ids.contains(entry.id) {
            let words = entry.words.trimmingCharacters(in: .whitespacesAndNewlines)
            for surface in surfaces {
                for index in surface.marks.indices where surface.marks[index].id == entry.id { surface.marks[index].livePin?.words = words }
            }
            windows.write(words, on: entry.id)
        }
    }

    /// Esc with the field closed: the unsent pins in sight without words go.
    func discardPins() {
        rememberOwedWords(on: pinsEscTakes)
        drop(pins.discardTakenByEsc(waiting: waitingPins))
    }

    /// Takes these pins off the screen unsent. An answer's mark one of them took comes back.
    func drop(_ entries: [LivePins.Entry]) {
        guard !entries.isEmpty else { return }
        for taken in entries.compactMap(\.taken) where asks.isAnswer(taken.mark.id) { putBack(taken) }
        veil.lift(for: Set(entries.map(\.id)), because: "its pin went")
        remove(Set(entries.map(\.id)))
        showMarks()
        closeEmpty(fade: LiveMarksLayer.removalFade)
    }

    /// These marks left the screen, or went with their window. An answer's marks a pin took go for good
    /// with it, and the field moves off a pin that went.
    func pinsLeft(_ ids: Set<Mark.ID>) {
        veil.lift(for: ids, because: "its pin went")
        let hadKeys = note?.hasKeys == true
        let (gone, step) = pins.left(ids, waiting: waitingPins)
        let taken = Set(gone.compactMap { $0.taken?.mark.id })
        if !taken.isEmpty { run(asks.reduce(.removed(taken))) }
        switch step {
        case .open: showNote(takingKeys: hadKeys)
        case .close: closeNote()
        case .send, nil: showReturn()
        }
    }

    /// The pins, for `[state]`.
    var pinsJSON: [[String: Any]] {
        let waiting = waitingPins
        return (pins.unsent + pins.sent).map { entry in
            ["number": entry.number, "words": entry.words.split(whereSeparator: \.isWhitespace).count, "sent": pins.isSent(entry.id),
             "open": pins.open == entry.id, "inSight": !waiting.contains(entry.id)]
        }
    }

    /// Whether the field may open on the pins of an ask the person stopped. Esc closes any field, and drops words
    /// heard for no pin, first. The × can be clicked with either there, and what is typed or said stays where it is.
    var fieldMayOpen: Bool {
        let isTypingReply = actionsPanels.values.contains(where: \.isTyping)
        let hasHeardWords = listenings.contains { !$0.words.isEmpty }
        return mayInk() && note == nil && !hasHeardWords && !isTypingReply
    }

    /// An ask was stopped or failed: its pins are unsent again. With `openingField`, the field opens on the
    /// newest of them.
    func takeBackPins(openingField: Bool) {
        keepWords()
        pins.giveBack(asks.noteInk, openingField: openingField)
        if openingField, let open = pins.open { showAtEdge(open) }
        takeBackPicture()
        if openingField {
            showNote()
        } else {
            showReturn()
        }
        Log.write("[live-ink] \(openingField ? "note reopened" : "pins back") pins=\(pins.unsent.count)")
    }
}
