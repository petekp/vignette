import AppKit

// MARK: Placing pins

extension LiveInk {
    /// The press under way, and the pin its area becomes.
    struct Press {
        var press: LivePinPress
        let id = UUID()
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
        showFieldForChord()
        if note?.pressList(at: point) == true {
            holdUsesNote = true
            return
        }
        if let note, note.isShown, note.globalFrame?.contains(point) == true {
            holdUsesNote = true
            let menus = LiveMenus.open()
            guard !menus.isEmpty else { return note.takeKeys() }
            keepWords()
            pins.open(notePlace?.anchor ?? pins.open)
            openNoteOnceClosed(menus)
            return
        }
        guard !shownReplies().values.contains(where: { $0.note.contains(point) }) else { return }
        noteMayMove(from: point)
        prepareResponder()
        turnedAt = Date()
        press = Press(press: LivePinPress(at: point))
    }

    func dragged(to point: CGPoint) {
        guard var press else { return }
        press.press.move(to: point, dragDistance: Settings.shared.data.ui.dragDistance)
        self.press = press
        noteMayMove(from: point)
        if let area = press.press.area { showArea(area, of: press.id) }
    }

    /// The button came up: a click opens the pin or picks the answer's mark it is on, or drops a pin, and
    /// a drag's area becomes its pin's.
    @discardableResult
    func released() -> Outcome {
        guard let press else { return .nothing }
        self.press = nil
        hover(at: nil)
        let outcome = press.press.isDrag
            ? placePin(press.id, at: press.press.placed(smallest: Settings.shared.data.ui.smallestRectangle))
            : click(at: press.press.start)
        Log.write("[live-ink] \(outcome.description) marks=\(marks.count)")
        return outcome
    }

    /// Drops the press under way, and the area it was drawing.
    func cancelPress() {
        guard let press else { return }
        self.press = nil
        for surface in surfaces where surface.marks.contains(where: { $0.id == press.id }) {
            surface.marks.removeAll { $0.id == press.id }
            draw(surface)
        }
    }

    private func click(at point: CGPoint) -> Outcome {
        switch hit(at: point) {
        case .unsent(let entry):
            openField(on: entry.id)
            return .opened(entry.number)
        case .sent: return .nothing
        case .answer(let mark): return pick(mark, at: point)
        case nil: return placePin(at: .point(point))
        }
    }

    /// Draws the area of the drag under way, above every window. It goes onto the window under it once the
    /// button is up. Only the screens it is on are drawn again, since this runs for every move.
    private func showArea(_ place: Pin.Place, of id: Mark.ID) {
        guard let number = pins.nextNumber, case .area(let frame, _) = place, frame.width > 0, frame.height > 0 else { return }
        let among = inking.isEmpty ? activeSurfaces() : inking
        let drawing = among.filter { $0.marks.contains { $0.id == id } }
        if drawing.isEmpty {
            hover(at: nil)
            drawingOn.insert(id)
        }
        drawing.forEach { $0.marks.removeAll { $0.id == id } }
        let mark = pinMark(id, number: number, at: place)
        guard let home = home(of: mark, among: among) else { return }
        add(mark, on: home, among: among, markStyle: Settings.shared.data.ui.markStyle)
        for surface in among where surface.marks.contains(where: { $0.id == id }) || drawing.contains(where: { $0 === surface }) { draw(surface) }
        drawingOn.remove(id)
    }

    private func pinMark(_ id: Mark.ID, number: Int, at place: Pin.Place) -> Mark {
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
    func placePin(_ id: Mark.ID = UUID(), at place: Pin.Place, taking taken: LivePins.Taken? = nil) -> Outcome {
        guard let number = pins.nextNumber else {
            NSSound.beep()
            return .nothing
        }
        keepWords()
        let mark = pinMark(id, number: number, at: place)
        let among = inking.isEmpty ? activeSurfaces() : inking
        let menus = LiveMenus.open()
        pins.place(id, taking: taken)
        _ = asks.reduce(.drew(id))
        let isDrawn = surfaces.contains { $0.marks.contains { $0.id == id } }
        if !isDrawn { drawingOn.insert(id) }
        surfaces.forEach { $0.marks.removeAll { $0.id == id } }
        let target = taken?.window.flatMap(windows.target(id:)) ?? windows.target(under: LiveWindows.point(of: mark))
        let isOverMenu = menus.contains { menu in mark.shapeExtent.map(menu.frame.intersects) == true }
        if isOverMenu {
            overMenus.insert(id)
            pinsAfterMenus[id] = target?.id
        }
        if let target, !isOverMenu {
            // The area was drawn on the screen's surface. In one turn, so no frame shows two of it.
            if isDrawn { surfaces.forEach { $0.overlay.marks.handOff([id]) } }
            windows.pin(mark, to: target)
        } else if let home = home(of: mark, among: among) {
            add(mark, on: home, among: among, markStyle: Settings.shared.data.ui.markStyle)
        }
        if let taken { takeOff([taken.mark.id]) }
        holdUsesNote = true
        showMarks()
        prefetch(at: mark.livePin?.tip ?? LiveWindows.point(of: mark), showingMenu: !overMenus.isEmpty)
        moveFieldToPin(past: menus)
        listenForNextPin()
        if case .area = place { return .placed(.area) }
        return .placed(.point)
    }

    /// The field goes to `pins.open` with the keys, once `menus` have closed: an open menu would take them.
    private func moveFieldToPin(past menus: [LiveMenus.Window]) {
        guard menus.isEmpty else { return openNoteOnceClosed(menus) }
        menusWaiting = nil
        pinOverMenus()
        showNote()
    }

    // MARK: Clicking a mark

    enum Hit {
        case unsent(LivePins.Entry)
        case sent
        /// An answer's shape, from a click on it or on its label.
        case answer(Mark)
    }

    /// What a click at `point` lands on, among the marks that show there and on the screen's surface.
    func hit(at point: CGPoint) -> Hit? {
        let showing = LiveWindows.windows(showingAt: point)
        let onSurface = surfacesInSight.first { $0.overlay.globalFrame.contains(point) }?.marks ?? []
        let marks = windows.marks.filter { $0.shown && showing.contains($0.window) }.map(\.mark) + onSurface
        let markStyle = Settings.shared.data.ui.markStyle
        if let index = Self.pinHit(at: point, in: marks, markStyle: markStyle) {
            return pins.entry(marks[index].id).map(Hit.unsent) ?? .sent
        }
        let answers = marks.filter { $0.agent && $0.focus == nil && $0.popover == nil && asks.isAnswer($0.id) }
        let sizes = answerSizes
        guard let index = Self.answerHit(at: point, in: answers, markStyle: markStyle, noteBox: { LiveAnswerLayout.noteBox($0, sizes: sizes) })
        else { return nil }
        return shape(named: answers[index], among: answers).map(Hit.answer)
    }

    /// The shape a label names, or the mark itself when it is one.
    private func shape(named mark: Mark, among answers: [Mark]) -> Mark? {
        guard mark.kind == .text else { return mark }
        let finding = asks.answer(of: mark.id).flatMap(asks.ask)?.findings.first { $0.contains(mark.id) } ?? []
        return answers.first { $0.kind != .text && finding.contains($0.id) }
    }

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

    /// The unsent pins out of sight: on a minimized window, or on another Space.
    var waitingPins: Set<Mark.ID> {
        guard !pins.unsent.isEmpty else { return [] }
        return Set(pins.unsent.map(\.id)).subtracting(marksInSight)
    }

    /// The unsent pins Esc leaves where they are: those out of sight, and while the chord is up, those an ask
    /// gave back with no field opening on them, and the person has not opened since.
    var pinsEscPassesOver: Set<Mark.ID> {
        isInking ? waitingPins : waitingPins.union(pins.givenBack.intersection(pins.unsent.map(\.id)))
    }

    /// The field goes to an unsent pin, with its words and the keys.
    func openField(on id: Mark.ID) {
        keepWords()
        pins.open(id)
        holdUsesNote = true
        moveFieldToPin(past: LiveMenus.open())
        listenForNextPin()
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
            heldReturn.swallow()
            return note.send()
        }
        // The field has not moved to the newest pin yet: a menu is closing.
        guard notePlace?.anchor == open else { return }
        keepWords()
        turnedAt = Date()
        take(command ? pins.pressCommandReturn(waiting: waitingPins) : pins.pressReturn(waiting: waitingPins))
    }

    private func take(_ turn: LivePins.Turn) {
        follow(turn.step)
        drop(turn.removed)
    }

    /// Sends every pin but `passedOver`, as the person stopped talking.
    func sendSaidPins(passingOver passedOver: Set<Mark.ID>) {
        sendingOnRelease = true
        take(pins.pressCommandReturn(waiting: passedOver))
        sendingOnRelease = false
    }

    private func follow(_ step: LivePins.Step) {
        switch step {
        case .open:
            showNote()
        case .close:
            heldReturn.swallow()
            closeNote()
        case .send(let ids):
            heldReturn.swallow()
            stamp(ids)
            note?.send(pins.quote(ids))
        }
    }

    /// Puts `words` on the open pin, or the newest unsent one, and sends as ⌘Return does, as the debug command
    /// does. Without words, or with no unsent pin, asks again about the pins asked about last.
    func askAsCommand(_ words: String, to agent: AgentClient,
                      sendingTo session: (destination: AgentDestination, title: String)? = nil) -> Result<Void, LiveResponder.Failure> {
        keepWords()
        guard let id = pins.open ?? pins.unsent.last?.id, !words.isEmpty else { return ask(words, to: agent, sendingTo: session) }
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

    /// Esc with the field closed: the unsent pins go, but those Esc passes over.
    func discardPins() {
        drop(pins.discardUnsent(waiting: pinsEscPassesOver))
    }

    /// Takes these pins off the screen unsent. An answer's mark one of them took comes back.
    func drop(_ entries: [LivePins.Entry]) {
        guard !entries.isEmpty else { return }
        for taken in entries.compactMap(\.taken) where asks.isAnswer(taken.mark.id) { putBack(taken) }
        remove(Set(entries.map(\.id)))
        showMarks()
        closeEmpty(fade: LiveMarksLayer.removalFade)
    }

    /// These marks left the screen, or went with their window. An answer's marks a pin took go for good
    /// with it, and the field moves off a pin that went.
    func pinsLeft(_ ids: Set<Mark.ID>) {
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
        (pins.unsent + pins.sent).map { entry in
            ["number": entry.number, "words": entry.words.split(whereSeparator: \.isWhitespace).count, "sent": pins.isSent(entry.id),
             "open": pins.open == entry.id]
        }
    }

    /// Whether the field may open on the pins of an ask the person stopped. Esc closes any field, and drops words
    /// heard for no pin, first. The × can be clicked with either there, and what is typed or said stays where it is.
    var fieldMayOpen: Bool {
        let isTypingReply = actionsPanels.values.contains(where: \.isTyping)
        let hasHeardWords = listening?.words.isEmpty == false
        return mayInk() && note == nil && !hasHeardWords && !isTypingReply
    }

    /// An ask was stopped or failed: its pins are unsent again. With `openingField`, the field opens on the
    /// newest of them.
    func takeBackPins(openingField: Bool) {
        keepWords()
        pins.giveBack(asks.noteInk, openingField: openingField)
        takeBackPicture()
        if openingField {
            showNote()
        } else {
            showReturn()
        }
        Log.write("[live-ink] \(openingField ? "note reopened" : "pins back") pins=\(pins.unsent.count)")
    }

    // MARK: What a click lands on

    /// How far past its stroke's edge a click still picks an answer's mark, and past any mark the pointer
    /// still counts as on live ink.
    nonisolated static let pickReach: CGFloat = 12
    /// How far past a teardrop or an area's outline a click still opens its pin. Short, since a pin may go close
    /// beside it, but past the tip, so the second click of a double click opens the pin the first one placed.
    nonisolated static let pinReach: CGFloat = 4

    /// The index of the pin a click at `point` lands on: the topmost teardrop, or else the topmost area's outline.
    nonisolated static func pinHit(at point: CGPoint, in marks: [Mark], markStyle: MarkStyle) -> Int? {
        let onTeardrop = marks.lastIndex { mark in
            guard let pin = mark.livePin else { return false }
            return pin.square(markStyle.pin).insetBy(dx: -pinReach, dy: -pinReach).contains(point)
        }
        return onTeardrop ?? marks.lastIndex { mark in
            guard mark.livePin?.area != nil, let distance = EditorGeometry.strokeDistance(from: point, to: mark, pointScale: 1) else { return false }
            return distance <= markStyle.strokeWidth / 2 + pinReach
        }
    }

    /// The index of the mark a click at `point` picks: the topmost label it is on, or whose stroke it is
    /// near, or else the smallest loop or box it is inside, since that is where a hand goes to take what is
    /// circled. `noteBox` gives what a label draws.
    nonisolated static func answerHit(at point: CGPoint, in marks: [Mark], markStyle: MarkStyle,
                                      noteBox: (Mark) -> CGRect? = { _ in nil }) -> Int? {
        let near = marks.lastIndex { mark in
            if let box = noteBox(mark) { return box.contains(point) }
            guard let distance = EditorGeometry.strokeDistance(from: point, to: mark, pointScale: 1) else { return false }
            return distance <= markStyle.strokeWidth / 2 + pickReach
        }
        if let near { return near }
        let around = marks.indices.compactMap { index -> (index: Int, area: CGFloat)? in
            switch marks[index].geometry {
            case .ellipse(let frame) where EditorGeometry.ellipse(frame, contains: point): (index, frame.width * frame.height)
            case .rectangle(let frame) where frame.contains(point): (index, frame.width * frame.height)
            default: nil
            }
        }
        return around.min { $0.area < $1.area }?.index
    }
}
