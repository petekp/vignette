import AppKit

// MARK: The veil

extension LiveInk {
    /// Dims the display `mark`'s pin is on but for the box the person drew and their other unsent boxes: as the box is dragged, and once it is `placed`. A point lifts it, since the person has turned to another
    /// place. A pin placed with words, said before it was there, gets none.
    func showVeil(round mark: Mark, placed: Bool) {
        guard let pin = mark.livePin else { return }
        let entry = pins.entry(mark.id)
        guard entry?.hasWords != true else { return veil.lift(from: [mark.id], because: "the pin has words") }
        // An answer's shape a click picked is a box the agent drew.
        guard entry?.taken == nil, let box = Self.box(of: mark) else {
            return placed ? veil.lift(because: "a pin was placed with no box drawn") : veil.rest(for: mark.id)
        }
        let appKitTip = CGPoint(x: pin.tip.x, y: StateReport.primaryHeight - pin.tip.y)
        guard let screen = NSScreen.screens.first(where: { NSMouseInRect(appKitTip, $0.frame, false) }), let display = Self.display(of: screen) else { return }
        let opening = LiveVeilOpening(boxes: (veil.boxes(beside: mark.id) ?? otherBoxes(than: mark.id)) + [box])
        let wasUp = veil.pin == mark.id
        let isNew = veil.show(opening, for: mark.id, on: screen, display: display, strength: Self.veilStrength(round: pin), placed: placed)
        if isNew { keepSurfacesOverVeil() }
        if placed || !wasUp { keepPinsOverVeil(for: mark.id) }
        guard placed else { return }
        let app = window(of: mark.id).flatMap(windows.target(id:))?.pid
        veil.liftOnceAway(from: mark.id, pinnedOn: app, returningTo: FocusReturn.shared.previousAppID)
    }

    private static func box(of mark: Mark) -> LiveVeilOpening.Box? {
        let smallest = Settings.shared.data.ui.smallestRectangle
        return mark.livePin.flatMap { LiveVeilOpening.Box($0, id: mark.id, smallest: smallest) }
    }

    /// The boxes the person drew and has not sent, but for `pin`'s: those in sight, with no other window over them.
    private func otherBoxes(than pin: Mark.ID) -> [LiveVeilOpening.Box] {
        let drawn = Set(pins.unsent.filter { $0.id != pin && $0.taken == nil }.map(\.id))
        guard !drawn.isEmpty else { return [] }
        let list = windowList
        return shownMarks.filter { mark in
            guard drawn.contains(mark.id) else { return false }
            return windows.window(of: mark.id).map { $0 == windows.target(under: LiveWindows.point(of: mark), among: list)?.id } ?? true
        }.compactMap(Self.box(of:))
    }

    /// Darker over a dark page, where the same dim shows less. Before the screen is read, as over a light one.
    private static func veilStrength(round pin: LivePin) -> CGFloat {
        let ui = Settings.shared.data.ui
        let page = InkBackdrop.shared.brightness(in: (pin.area ?? CGRect(origin: pin.tip, size: .zero)).insetBy(dx: -40, dy: -40))
        let isDark = page.map { $0 <= LivePacket.Luminance.dark } ?? false
        return isDark ? ui.liveInkVeilDark : ui.liveInkVeilLight
    }

    /// The chord went down: a press may dim any display.
    func holdVeilReady() {
        let screens = NSScreen.screens.compactMap { screen in Self.display(of: screen).map { ($0, screen) } }
        if veil.holdReady(on: screens) { keepSurfacesOverVeil() }
    }

    /// The field hangs at `place` now. On another pin than the veil's, the person has turned to that one.
    func fieldHung(at place: PopoverPlace) {
        guard let pin = place.anchor else { return }
        // Its pin may have gone onto a window only now, once a menu closed.
        if pin == veil.pin { keepPinsOverVeil(for: pin) }
        if press == nil, let veiled = veil.pin, veiled != pin { veil.lift(because: "the field went to another pin") }
    }

    /// An ask that failed says why in a reply, which has to be readable.
    func liftVeil(for effects: [LiveAsks.Effect]) {
        for effect in effects {
            switch effect {
            case .say, .notice, .restore(_, .some, _, _): veil.lift(because: "an ask failed")
            default: break
            }
        }
    }

    /// A window's overlay floats for a moment as its app comes forward. Its marks stay as dim as they were.
    func keepVeilOverWindows() {
        if veil.comeForward(under: windows.backmostOverVeil) { keepSurfacesOverVeil() }
    }

    /// The unsent pins on windows, and the comment field, show in front of the veil until it is gone.
    private func keepPinsOverVeil(for pin: Mark.ID) {
        guard veil.pin == pin else { return }
        veil.onGone = { [weak self] in self?.windows.sinkFromVeil() }
        windows.riseOverVeil(pin, and: Set(pins.unsent.map(\.id)), among: windowList)
    }

    /// A panel comes up in front of its level, where the surfaces that hold pins on no window are.
    private func keepSurfacesOverVeil() {
        for surface in surfacesInSight where surface.overlay.level == LiveInkOverlay.restingLevel { surface.overlay.orderFrontRegardless() }
    }
}
