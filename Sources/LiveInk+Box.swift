import AppKit

// MARK: The box of an open comment as an object

extension LiveInk {
    /// Keeps the tap on and told what it takes presses on, and ends a selection whose field lost the keys. The main run loop asks
    /// before each wait, as it does `holdEscape`.
    func followBoxes() {
        let hasPins = isOn && !pins.unsent.isEmpty
        if pins.unsent.isEmpty { boxes.put = [:] }
        guard hasPins || boxes.tap != nil || boxes.selected != nil || boxes.drag != nil else { return }
        if let drag = boxes.drag, !mayDrag(drag.id) { endDrag() }
        endSelectionWhenOver()
        // The tap keeps what it took until the button is up.
        guard boxes.tap?.holdsPress != true || forgetsLostPress() else { return }
        let shown = hasPins && !isInking && press == nil && !ownMenus.isOpen && mayInk() ? boxesInSight() : []
        guard !shown.isEmpty else { return letGoOfBoxes() }
        if boxes.tap == nil, boxes.mayAskForTap(at: CACurrentMediaTime()) { startBoxTap() }
        let watch = LiveBoxTap.Watch(boxes: shown, popovers: popoversInSight(), ownWindows: Self.windowsThatTakePresses(),
                                     ownTitled: Self.numbers(of: LiveWindows.titledWindows()),
                                     screens: StateReport.screenFrames, visible: NSScreen.screens.map { StateReport.flipped($0.visibleFrame) })
        guard watch != boxes.watch else { return }
        boxes.watch = watch
        boxes.tap?.watch(watch)
        showSelection()
        lookUnderPointer()
    }

    private func startBoxTap() {
        boxes.tap = boxes.startTap { [weak self] input in self?.boxActed(input) }
        guard boxes.tap != nil else {
            if boxes.tapRefusedAt == nil { Log.write("[live-ink] macOS refused the box tap: a press on a box goes to the app") }
            boxes.tapRefusedAt = CACurrentMediaTime()
            return
        }
        boxes.tapRefusedAt = nil
        boxes.pointerWatch = [GlobalEvents.shared.add(matching: .mouseMoved) { [weak self] event in
            self?.boxes.pointer = CGPoint(x: event.locationInWindow.x, y: StateReport.primaryHeight - event.locationInWindow.y)
            self?.boxes.pointerAtRelease = nil
            self?.lookUnderPointer()
        }]
        boxes.pointerLook = Timer.scheduledTimer(withTimeInterval: 0.15, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.lookWherePointerIs() }
        }
    }

    /// macOS does not pass every move on, and can leave out the last ones before the pointer rests.
    private func lookWherePointerIs() {
        let pointer = Self.pointer
        guard boxes.tap?.holdsPress == false, pointer != boxes.pointerAtRelease, pointer != boxes.pointer || boxes.looked != nil else { return }
        boxes.pointer = pointer
        boxes.pointerAtRelease = nil
        lookUnderPointer()
    }

    /// Live ink's own tap takes the release of a press that the chord went down in, so this one never hears it.
    private func forgetsLostPress() -> Bool {
        guard boxes.drag == nil, !LiveInkTap.isButtonDown else {
            boxes.buttonUpSince = nil
            return false
        }
        let now = CACurrentMediaTime(), since = boxes.buttonUpSince ?? now
        boxes.buttonUpSince = since
        guard now - since > LiveBoxHand.releaseIsLate else { return false }
        boxes.buttonUpSince = nil
        boxes.tap?.forgetPress()
        return true
    }

    private func letGoOfBoxes() {
        boxes.tap?.stop()
        boxes.tap = nil
        boxes.pointerWatch.forEach(GlobalEvents.shared.remove)
        boxes.pointerWatch = []
        boxes.pointerLook?.invalidate()
        boxes.pointerLook = nil
        boxes.watch = LiveBoxTap.Watch()
        point(at: nil)
    }

    /// The unsent comments a press can take hold of: the open one first, then the newest.
    private func boxesInSight() -> [LiveBox] {
        let away = waitingPins.union(flyingBack), style = Settings.shared.data.ui.markStyle.pin
        let marks = Dictionary(drawnMarks.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let open = note?.isShown == true ? notePlace?.anchor : nil
        let newestFirst = pins.unsent.reversed().filter { !away.contains($0.id) }
        return (newestFirst.filter { $0.id == open } + newestFirst.filter { $0.id != open }).compactMap { entry in
            guard let pin = marks[entry.id]?.livePin else { return nil }
            let isOpen = entry.id == open
            return LiveBox(id: entry.id, place: pin.place, marker: pin.square(style), window: windows.window(of: entry.id), isOpen: isOpen,
                           takesInside: isOpen && note?.hasKeys == true, isMovable: room(for: entry.id) != nil)
        }
    }

    private func popoversInSight() -> [CGRect] {
        [note?.isShown == true ? note?.globalFrame : nil].compactMap { $0 } + shownReplies().values.map(\.note)
    }

    /// Vignette's windows that take a press, but for the popovers, whose windows are larger than they look.
    private static func windowsThatTakePresses() -> Set<CGWindowID> {
        numbers(of: NSApp.windows.filter {
            $0.isVisible && !$0.ignoresMouseEvents && !($0 is PopoverPanel || $0 is PopoverPressCatcher || $0 is LiveInkOverlay)
        })
    }

    /// A window that has not been on the screen has no number yet.
    private static func numbers(of windows: [NSWindow]) -> Set<CGWindowID> {
        Set(windows.compactMap { CGWindowID(exactly: $0.windowNumber) })
    }

    // MARK: Where a box is and may go

    /// Pin `id` in points from the top left of its window, and where that is, or as it is on the screen with no window.
    func boxPin(_ id: Mark.ID) -> (pin: LivePin, origin: CGPoint)? {
        if let (mark, window) = windows.placed(id) { return mark.livePin.map { ($0, window.frame.origin) } }
        return screenMarks.first { $0.id == id }?.livePin.map { ($0, .zero) }
    }

    /// What box `id` stays inside, in the points of `boxPin`. Nil for one that stays where it is: its window closed, a menu is still
    /// open over it, the agent drew it, or the only picture of it does not show its place.
    func room(for id: Mark.ID) -> CGRect? {
        guard let entry = pins.entry(id), !pins.isSent(id), !boxes.stranded.contains(id), !overMenus.contains(id),
              let pin = boxPin(id)?.pin else { return nil }
        let isAgentsArea = entry.taken != nil && pin.area != nil
        guard !isAgentsArea else { return nil }
        let lastPicture = prepared.flatMap { $0.of.isLastPicture ? $0 : nil }
        guard let window = windows.placed(id)?.window else {
            return lastPicture == nil ? StateReport.screenFrames.first { $0.contains(pin.tip) } : nil
        }
        guard let lastPicture else { return CGRect(origin: .zero, size: window.frame.size) }
        return lastPicture.of.room(for: id, on: window.id, of: window.frame.size, in: lastPicture.plan)
    }

    /// Puts box `id` at `place`, in the points of `boxPin`. It is drawn there at the next step of its motion.
    func putBox(_ id: Mark.ID, at place: Pin.Place) {
        let markStyle = Settings.shared.data.ui.markStyle
        windows.put(id, at: place, markStyle: markStyle)
        if let window = windows.window(of: id) { boxes.put[id] = (place, window) }
        for surface in surfaces {
            for index in surface.marks.indices where surface.marks[index].id == id { surface.marks[index].put(at: place, markStyle: markStyle) }
        }
        if veil.pin == id, let mark = shownMarks.first(where: { $0.id == id }) { showVeil(round: mark, placed: false) }
        stepBoxes()
    }

    // MARK: Presses

    func boxActed(_ input: LiveBoxTap.Input) {
        switch input {
        case .pressed(let id, let part, let point, let clicks): pressBox(id, on: part, at: point, clicks: clicks)
        case .released(let point):
            boxes.pointer = point
            boxes.pointerAtRelease = Self.pointer
            drag(to: point)
            endDrag()
        case .interrupted: endDrag()
        }
    }

    /// The comment opens, if it is not open, and its box is selected. The second click of a double click goes to its words.
    private func pressBox(_ id: Mark.ID, on part: LiveBox.Part, at point: CGPoint, clicks: Int) {
        endDrag()
        guard pins.entry(id) != nil, !pins.isSent(id), mayInk(), !isInking else { return }
        handOffs.filter { $0.pin == id }.forEach(endHandOff)
        let wasSelected = boxes.selected == id
        if notePlace?.anchor == id, let note {
            if note.search.open != nil { note.search.leavePickingNamed() }
            note.endComposing()
            note.takeKeys()
        } else if !openField(on: id) {
            return
        }
        selectBox(clicks == 2 && wasSelected ? nil : id)
        self.point(at: (id, part))
        if boxes.showsResize { cursor.keepAsKeysCome() }
        guard let room = room(for: id), let (pin, origin) = boxPin(id), let place = boxPlace(id) else { return }
        let grab = CGPoint(x: point.x - origin.x, y: point.y - origin.y)
        boxes.drag = LiveBoxHand.Drag(id: id, drag: LiveBoxDrag(part: part, start: place, grab: grab, room: room), from: pin.place, origin: origin)
        makeRoomForLight(of: id, in: room)
        stepBoxes()
    }

    /// Has the window's overlay reach past `room` as far as a box at its edge draws.
    func makeRoomForLight(of id: Mark.ID, in room: CGRect) {
        guard let pin = boxPin(id)?.pin else { return }
        let side = pin.square(Settings.shared.data.ui.markStyle.pin).width, light = PinGel.margins.atRest * 2
        windows.makeRoom(for: id, reach: room.insetBy(dx: -side - light, dy: -side - light))
    }

    func selectBox(_ id: Mark.ID?) {
        boxes.selectedAt = CACurrentMediaTime()
        guard id != boxes.selected else { return }
        boxes.selected = id
        boxes.arrows = nil
        if id != nil, boxes.keys == nil {
            boxes.keys = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] key in self?.takesBoxKey(key) == true ? nil : key }
        } else if id == nil {
            boxes.keys.map(GlobalEvents.shared.remove)
            boxes.keys = nil
        }
        showSelection()
    }

    private func endSelectionWhenOver() {
        guard let selected = boxes.selected else { return }
        // The field takes the keys a turn or two after the press when it opens on another comment.
        let isOpening = CACurrentMediaTime() - boxes.selectedAt < 0.4
        let isOpen = pins.open == selected && (note?.hasKeys == true || isOpening)
        if !isOpen { selectBox(nil) }
    }

    /// Gives every box the look of what it is now: selected, pointed at, or neither.
    private func showSelection() {
        let ids = Set([boxes.selected, boxes.hovered?.id, boxes.drag?.id].compactMap { $0 }).union(boxes.motions.keys)
        for id in ids {
            var motion = boxes.motions[id] ?? LiveBoxMotion()
            motion.isSelected = boxes.selected == id
            motion.isPointedAt = boxes.hovered?.id == id
            motion.isMovable = room(for: id) != nil
            guard motion != boxes.motions[id] else { continue }
            boxes.motions[id] = motion
            stepBoxes()
        }
    }

    // MARK: The pointer over a box

    private func lookUnderPointer() {
        guard boxes.drag == nil, !isInking, let pointer = boxes.pointer else { return }
        let now = CACurrentMediaTime()
        guard let box = boxes.watch.boxes.first(where: { $0.part(at: pointer) != nil }), let part = box.part(at: pointer) else { return point(at: nil) }
        let isSameAsBefore = boxes.looked?.id == box.id && boxes.looked?.part == part
        // The window list is slow to read, and the pointer moves many times a refresh.
        guard !isSameAsBefore || now - boxes.lookedAt > 0.3 else { return }
        boxes.looked = (box.id, part)
        boxes.lookedAt = now
        point(at: LiveBoxTap.owner(of: pointer, in: boxes.watch, windows: { WindowList.onScreen() }, own: ProcessInfo.processInfo.processIdentifier))
    }

    private func point(at hit: (id: Mark.ID, part: LiveBox.Part)?) {
        if hit == nil { boxes.looked = nil }
        let changed = hit?.id != boxes.hovered?.id || hit?.part != boxes.hovered?.part
        guard changed else { return }
        boxes.hovered = hit
        showSelection()
        if let hit, case .side(let side) = hit.part, room(for: hit.id) != nil { return holdResizePointer(side) }
        letGoOfResizePointer()
    }

    private func holdResizePointer(_ side: EditorCore.HandlePosition) {
        boxes.showsResize = true
        cursor.hold { [weak self] in
            // Over a popover the moves go to its window, and not to the watch on other apps' events.
            if let self, boxes.drag == nil, popoversInSight().contains(where: { $0.contains(Self.pointer) }) {
                DispatchQueue.main.async { self.point(at: nil) }
                return .arrow
            }
            return EditorView.cursor(.resize(side))
        }
    }

    private func letGoOfResizePointer() {
        guard boxes.showsResize else { return }
        boxes.showsResize = false
        // While inking the pointer is the Comment cursor's to hold.
        if !isInking { cursor.letGo(to: .arrow) }
    }

    // MARK: Dragging

    private func mayDrag(_ id: Mark.ID) -> Bool {
        pins.entry(id) != nil && !pins.isSent(id) && !isInking && mayInk() && marksInSight.contains(id)
    }

    func drag(to point: CGPoint) {
        guard var drag = boxes.drag, let (pin, origin) = boxPin(drag.id), let now = boxPlace(drag.id) else { return }
        // Its window went from under the hand.
        guard origin == drag.origin else { return endDrag() }
        let local = CGPoint(x: point.x - origin.x, y: point.y - origin.y)
        var motion = boxes.motions[drag.id] ?? LiveBoxMotion()
        let to = drag.drag.place(at: local)
        if !drag.isMoving {
            guard hypot(local.x - drag.drag.grab.x, local.y - drag.drag.grab.y) >= LiveBoxDrag.slack else { return }
            drag.isMoving = true
            boxes.drag = drag
            selectBox(drag.id)
            motion = boxes.motions[drag.id] ?? motion
            motion.isLifted = drag.movesAll
            motion.jumped(by: LiveBoxSides(from: to.place, to: now))
            waiting.stayWhereMoved(drag.id)
        }
        motion.isReduced = Settings.shared.motionScale == 0
        motion.give = motion.isReduced ? .zero : to.give
        boxes.motions[drag.id] = motion
        if to.place != pin.place { putBox(drag.id, at: to.place) }
    }

    /// The hand let go, or something took the box out of it: the box stays where it is, or goes back to where the drag began.
    func endDrag(puttingBack: Bool = false) {
        guard let drag = boxes.drag else { return }
        (boxes.drag, boxes.arrows) = (nil, nil)
        defer {
            let waiting = boxes.afterDrag
            boxes.afterDrag = []
            if !puttingBack { waiting.forEach { $0() } }
        }
        stepBoxes()
        guard drag.isMoving else { return }
        var motion = boxes.motions[drag.id] ?? LiveBoxMotion()
        motion.isLifted = false
        let now = boxPlace(drag.id) ?? drag.drag.start
        if puttingBack { motion.jumped(by: LiveBoxSides(from: drag.from, to: now)) } else { motion.letGo() }
        boxes.motions[drag.id] = motion
        if puttingBack {
            putBox(drag.id, at: drag.from)
            if drag.from != drag.drag.start { waiting.atEdge = drag.id }
        } else if now != drag.from, room(for: drag.id) != nil {
            rememberPlace(drag.from, of: drag.id)
        }
        boxes.pictureDue(for: drag.id) { [weak self] in self?.takePictureOfMoved() }
        Log.write("[live-ink] box \(puttingBack ? "put back" : drag.movesAll ? "moved" : "resized") pin=\(pins.entry(drag.id)?.number ?? 0)")
    }

    /// Runs `act` now, or as the drag under way ends.
    func whenHandLetsGo(_ act: @escaping @MainActor (LiveInk) -> Void) {
        guard boxes.drag != nil else { return act(self) }
        boxes.afterDrag.append { [weak self] in self.map(act) }
    }

    func rememberPlace(_ place: Pin.Place, of id: Mark.ID) {
        keepWords()
        recordChanges()
        undo.history.moved(id, from: place)
    }

    /// An Undo puts box `id` back at `place`.
    func putBoxBack(_ id: Mark.ID, at place: Pin.Place) {
        guard let room = room(for: id), let now = boxPlace(id) else { return }
        // Its window may be smaller now.
        let place = LiveBoxDrag.fitted(place, in: room)
        boxes.motions[id, default: LiveBoxMotion()].jumped(by: LiveBoxSides(from: place, to: now))
        boxes.arrows = nil
        putBox(id, at: place)
        boxes.pictureDue(for: id) { [weak self] in self?.takePictureOfMoved() }
    }

    /// Ends a drag where the box is, and has its picture be of that place, as before the comments are sent.
    func settleBoxes() {
        endDrag()
        takePictureOfMoved()
    }

    /// A box out of sight by then keeps its older picture, which shows it where it was put if its window closes (`redrawLastPicture`).
    func takePictureOfMoved() {
        guard boxes.hasPicturesDue else { return }
        // A look may have been put off while the popover moved, and one right after another skips what covers the marks.
        windows.lastCoverLook = 0
        windows.look()
        let moved = boxes.takePicturesDue().filter { pins.entry($0) != nil && !pins.isSent($0) }
        guard !moved.isEmpty else { return }
        // The copies that fly to the card were drawn where the pins were.
        standingBy?.pins = []
        standBy()
        if prepared?.of.isLastPicture == true {
            redrawLastPicture()
        } else if let id = moved.first(where: { !waitingPins.contains($0) }), let (pin, origin) = boxPin(id) {
            prefetch(at: CGPoint(x: pin.tip.x + origin.x, y: pin.tip.y + origin.y))
        }
    }

    /// Has a picture that cannot be taken again show the boxes where the person put them, those whose window closed since too.
    func redrawLastPicture() {
        guard let before = prepared?.of, before.isLastPicture else { return }
        for (id, put) in boxes.put { prepared?.move(id, to: put.place, on: put.window) }
        if prepared?.of != before { prepared?.redraw() }
    }

    // MARK: `[state]`

    var boxesJSON: [String: Any] {
        let number = { [pins] (id: Mark.ID?) -> Any in id.flatMap { pins.entry($0)?.number } ?? NSNull() }
        return ["tap": boxes.tap != nil, "selected": number(boxes.selected), "dragging": number(boxes.drag.flatMap { $0.isMoving ? $0.id : nil }),
                "pointedAt": number(boxes.hovered?.id), "moving": boxes.lastTick != nil,
                "movable": pins.unsent.filter { room(for: $0.id) != nil }.map(\.number)]
    }
}

extension LiveInk.Prepared {
    @MainActor mutating func move(_ id: Mark.ID, to place: Pin.Place, on window: CGWindowID) {
        of.move(id, to: place, on: window, markStyle: Settings.shared.data.ui.markStyle)
    }

    /// Draws the picture again with its pins where they are now.
    @MainActor mutating func redraw() {
        let before = packet, ink = of.ink, ui = Settings.shared.data.ui
        packet = Task { @MainActor in
            let packet = try await withTaskCancellationHandler { try await before.value } onCancel: { before.cancel() }
            return try await packet.redrawn(with: ink, style: ui.textStyle, markStyle: ui.markStyle)
        }
    }
}
