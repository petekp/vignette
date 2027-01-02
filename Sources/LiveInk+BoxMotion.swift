import AppKit

// MARK: The arrow keys and the motion of an open comment's box

extension LiveInk {
    // MARK: The arrow keys

    /// Moves the selected box with an arrow key, 10 points with Shift, or resizes it with Option. Any other key goes to the words.
    func takesBoxKey(_ key: NSEvent) -> Bool {
        guard let id = boxes.selected, let note, key.window === note.content.window, notePlace?.anchor == id, !note.isComposing else { return false }
        let step: CGVector? = switch key.keyCode {
        case 123: CGVector(dx: -1, dy: 0)
        case 124: CGVector(dx: 1, dy: 0)
        case 125: CGVector(dx: 0, dy: 1)
        case 126: CGVector(dx: 0, dy: -1)
        default: nil
        }
        let held = key.modifierFlags.intersection([.command, .control, .option, .shift])
        guard let step, held.isSubset(of: [.shift, .option]) else {
            let leavesItSelected: Set<UInt16> = [36, 48, 53, 76]
            if !leavesItSelected.contains(key.keyCode) { selectBox(nil) }
            return false
        }
        guard boxes.drag == nil, let room = room(for: id), let own = boxPin(id)?.pin.place, let place = boxPlace(id) else { return true }
        let points: CGFloat = held.contains(.shift) ? 10 : 1
        let next = LiveBoxDrag.nudged(place, by: CGVector(dx: step.dx * points, dy: step.dy * points), resizing: held.contains(.option), in: room)
        guard next != place else { return true }
        let now = CACurrentMediaTime()
        // Keys pressed one after another are one step of Undo.
        let goesOn = boxes.arrows.map { $0.id == id && now - $0.last < 1 } ?? false
        if !goesOn { rememberPlace(own, of: id) }
        boxes.arrows = (id, now)
        var motion = boxes.motions[id] ?? LiveBoxMotion()
        motion.isReduced = Settings.shared.motionScale == 0
        motion.jumped(by: LiveBoxSides(from: next, to: place))
        boxes.motions[id] = motion
        makeRoomForLight(of: id, in: room)
        waiting.stayWhereMoved(id)
        putBox(id, at: next)
        boxes.pictureDue(for: id) { [weak self] in self?.takePictureOfMoved() }
        return true
    }

    // MARK: The motion

    /// The motions of boxes whose comments were sent. None is selected or held any more.
    func boxMotions(of sent: [SentPin]) -> [LiveBoxMotion] {
        sent.map { pin in
            var motion = boxes.motions[pin.entry.id] ?? LiveBoxMotion()
            (motion.isSelected, motion.isPointedAt, motion.isLifted) = (false, false, false)
            return motion
        }
    }

    func stepBoxes() {
        guard boxes.lastTick == nil else { return }
        boxes.lastTick = CACurrentMediaTime()
        boxes.meter.use(screenRate: NSScreen.main?.maximumFramesPerSecond ?? 60)
        InkClock.shared.onTick(boxes) { [weak self] time in self?.stepBoxes(at: time) }
    }

    func stepBoxes(at time: CFTimeInterval) {
        let dt = min(max(time - (boxes.lastTick ?? time), 0), 1.0 / 30)
        boxes.lastTick = time
        boxes.meter.add(time)
        followHand(at: time)
        let edge = note?.shownPlace?.edge
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (id, var motion) in boxes.motions {
            guard let place = boxPlace(id) else {
                boxes.motions[id] = nil
                continue
            }
            motion.isReduced = Settings.shared.motionScale == 0
            motion.step(dt: dt, at: place, edge: notePlace?.anchor == id ? edge : nil)
            boxes.motions[id] = motion
            drawBox(id)
        }
        CATransaction.commit()
        guard boxes.drag == nil, boxes.motions.values.allSatisfy(\.isAtRest) else { return }
        for (id, motion) in boxes.motions {
            windows.makeRoom(for: id, reach: nil)
            if motion.look == LiveBoxLook() { boxes.motions[id] = nil }
        }
        InkClock.shared.onTick(boxes, nil)
        boxes.lastTick = nil
        boxes.meter.rest()
    }

    /// Draws box `id` where its motion has it now, and its field beside it.
    func drawBox(_ id: Mark.ID) {
        guard let motion = boxes.motions[id] else { return }
        let markStyle = Settings.shared.data.ui.markStyle
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        var noteMoved = windows.draw(id, look: motion.look, noteBehind: motion.behind, markStyle: markStyle)
        for surface in surfaces {
            guard let mark = surface.marks.first(where: { $0.id == id }) else { continue }
            if surface.overlay.marks.put(mark, look: motion.look, noteBehind: motion.behind, markStyle: markStyle) { noteMoved = true }
        }
        CATransaction.commit()
        if noteMoved { windows.noteMovedAt = CACurrentMediaTime() }
    }

    private func followHand(at time: CFTimeInterval) {
        guard let drag = boxes.drag, let tap = boxes.tap else { return endDrag() }
        if let pointer = tap.pointer { self.drag(to: pointer) }
        guard boxes.drag != nil else { return }
        guard !LiveInkTap.isButtonDown else {
            boxes.drag?.buttonUpSince = nil
            return
        }
        // The release is a moment behind the button. One that never comes ends the drag too.
        let since = drag.buttonUpSince ?? time
        boxes.drag?.buttonUpSince = since
        if time - since > LiveBoxHand.releaseIsLate { endDrag() }
    }
}
