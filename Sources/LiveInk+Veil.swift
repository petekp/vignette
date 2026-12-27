import AppKit

// MARK: The veil

extension LiveInk {
    /// Dims the display `mark`'s pin is on round it and its comment field: as its area is dragged, and once it is
    /// `placed`. A pin placed with words, said before it was there, gets none.
    func showVeil(round mark: Mark, placed: Bool) {
        guard let pin = mark.livePin else { return }
        guard pins.entry(mark.id)?.hasWords != true else { return veil.lift(from: [mark.id], because: "the pin has words") }
        let appKitTip = CGPoint(x: pin.tip.x, y: StateReport.primaryHeight - pin.tip.y)
        guard let screen = NSScreen.screens.first(where: { NSMouseInRect(appKitTip, $0.frame, false) }), let display = Self.display(of: screen) else { return }
        var opening = LiveVeilOpening(area: pin.area, tip: pin.tip, square: pin.square(Settings.shared.data.ui.markStyle.pin))
        // The field waits while a window is over the menu bar's level. The opening takes in its place before it shows.
        let field = notePlace?.anchor == mark.id ? notePlace : placed ? firstPlace(beside: mark) : nil
        if let field { opening = opening.taking(in: field.body) }
        let isNew = veil.show(opening, for: mark.id, on: screen, display: display, strength: Self.veilStrength(round: pin), placed: placed)
        if isNew { keepSurfacesOverVeil() }
        guard placed else { return }
        let app = window(of: mark.id).flatMap(windows.target(id:))?.pid
        veil.liftOnceAway(from: mark.id, pinnedOn: app, returningTo: FocusReturn.shared.previousApp?.processIdentifier)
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
        veil.takeIn(place.body, for: pin)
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
        if veil.comeForward() { keepSurfacesOverVeil() }
    }

    /// A panel comes up in front of its level, where the surfaces that hold pins on no window are.
    private func keepSurfacesOverVeil() {
        for surface in surfacesInSight where surface.overlay.level == LiveInkOverlay.restingLevel { surface.overlay.orderFrontRegardless() }
    }
}
