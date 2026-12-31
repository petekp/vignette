import AppKit

// MARK: The pointer's marker becomes the comment's

extension LiveInk {
    /// Where the marker of a press is.
    enum PressMarker {
        /// On the pointer, which keeps it.
        case onPointer
        /// On the pointer, until the next refresh begins.
        case leaving
        /// Off the pointer, which shows its cross alone.
        case onScreen
    }

    /// With Reduce Motion the pointer keeps its marker, and the comment's shows at its size.
    static var liftsMarker: Bool { Settings.shared.motionUI.pinBloomDuration > 0 }

    /// A press on a comment or an answer's mark may only open or pick it, so the marker stays on the pointer until that is a drag.
    func readyMarker(pointerHasIt: Bool) {
        guard let press, press.number != nil, Self.liftsMarker, hit(at: press.press.start) == nil else { return }
        guard pointerHasIt else {
            self.press?.marker = .onScreen
            return
        }
        self.press?.marker = .leaving
        // The pointer and the screen change apart, so both have a whole refresh to reach the display in.
        InkClock.shared.onTick(cursor) { [weak self] _ in self?.takeMarker() }
    }

    /// Draws the press's marker over the pointer's, and then takes that one off the pointer.
    private func takeMarker() {
        InkClock.shared.onTick(cursor, nil)
        guard let press, press.marker == .leaving else { return }
        self.press?.marker = .onScreen
        let pointer = press.press.pointer
        let lift = PinLift.offPointer(press.id, at: pointer, share: cursor.marker.share, scale: PinPointerMarker.pointerScale,
                                      whole: Settings.shared.data.ui.pinSize)
        show(press, at: .point(pointer))
        CATransaction.flush()
        cursor.change { [weak lift] took in
            lift?.pointerIsBare()
            Log.write(String(format: "[live-ink] marker left the pointer set-ms=%.1f", took * 1000))
        }
    }

    /// The press is a drag or comes up, so its marker leaves the pointer now, or grows out of its tip when the pointer had none.
    func haveMarker() {
        guard let press, press.number != nil, Self.liftsMarker, PinLift.of(press.id) == nil else { return }
        if press.marker != .onScreen, cursor.isHeld {
            self.press?.marker = .leaving
            return takeMarker()
        }
        let ui = Settings.shared.data.ui
        PinLift.fromTip(press.id, from: ui.pinSize * min(max(ui.pinBloomFrom, 0), 1), whole: ui.pinSize)
    }

    /// `press` has its pin at `mark` now. The marker grows from the moment the press is a drag.
    func moveMarker(of press: Press, to mark: Mark) {
        guard let pin = mark.livePin, let lift = PinLift.of(press.id) else { return }
        lift.move(to: pin.tip, facing: pin.orientation, pointer: press.press.pointer, from: press.press.start)
        if press.press.isDrag { lift.grow() }
    }

    /// The press comes up, and its pin goes to `place`.
    func sendMarker(to place: Pin.Place) {
        haveMarker()
        guard let press, let number = press.number, let lift = PinLift.of(press.id) else { return }
        let isDrawn = surfaces.contains { $0.marks.contains { $0.id == press.id } }
        if isDrawn { show(press, at: place) } else { moveMarker(of: press, to: pinMark(press.id, number: number, at: place)) }
        lift.letGo()
    }
}
