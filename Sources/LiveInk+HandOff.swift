import AppKit
import QuartzCore

/// A pin drawn on the screens' surfaces goes onto a window. What the window's overlay draws can reach the
/// display a refresh or two after a change on a surface does, so no one refresh can swap the copies. The surfaces keep
/// theirs up, the only one that can be seen, until the overlay's was drawn all but clear and the marker has stopped growing.
/// Then the two cross in small steps (`Crossing`), and one that shows late is a step behind.
@MainActor
final class PinHandOff: NSObject {
    /// The first refresh can come before the commit that draws the overlay's copy, and a new window came up as many as
    /// two refreshes after the commit that filled it.
    private static let refreshes = 6

    /// How strongly the two copies show, the surfaces' over the window's, as one goes and the other comes.
    struct Crossing: Equatable {
        static let steps = 12
        /// How opaque the glass is taken to be. A marker's body is about 0.75 and its light less, so together the copies look
        /// close to one all the way: two at their whole strength would be brighter, and two at half a dip.
        private static let density: Float = 0.7

        let window: Float
        var surface: Float { (1 - window) / (1 - Self.density * window) }

        init(step: Int) { window = Float(min(max(step, 0), Self.steps)) / Float(Self.steps) }
    }

    let pin: Mark.ID
    /// Where the surfaces' copy was drawn: the pin's tip, in global top-left points.
    let tip: CGPoint
    private var left = PinHandOff.refreshes
    private var step = 0
    private var link: ScreenLink?
    private let refreshed: (PinHandOff) -> Void

    init(_ pin: Mark.ID, tip: CGPoint, refreshed: @escaping (PinHandOff) -> Void) {
        self.pin = pin
        self.tip = tip
        self.refreshed = refreshed
        super.init()
        let appKitTip = CGPoint(x: tip.x, y: StateReport.primaryHeight - tip.y)
        link = ScreenLink(self, #selector(refresh)) {
            NSScreen.screens.first { NSMouseInRect(appKitTip, $0.frame, false) } ?? NSScreen.main ?? NSScreen.screens.first
        }
    }

    var crossing: Crossing { Crossing(step: step) }
    /// The last step has had a refresh of its own to show in.
    var isOver: Bool { step > Crossing.steps }

    func stop() { link?.invalidate() }

    @objc private func refresh() {
        if left > 0 {
            if !HeldPins.shared.isWaiting(pin) { left -= 1 }
        } else if PinLift.of(pin) == nil {
            step += 1
        }
        refreshed(self)
    }
}

/// Draws the pins held back while another layer shows them, one a refresh in number order: five drawn in one step miss a frame.
@MainActor
final class HeldPins {
    static let shared = HeldPins()

    private var waiting: [(pin: Mark.ID, number: Int, layer: LiveMarksLayer)] = []

    private init() {}

    func add(_ pin: Mark.ID, number: Int, on layer: LiveMarksLayer) {
        waiting.insert((pin, number, layer), at: waiting.firstIndex { $0.number > number } ?? waiting.endIndex)
        InkClock.shared.onTick(self) { [weak self] _ in self?.drawNext() }
    }

    func isWaiting(_ pin: Mark.ID) -> Bool { waiting.contains { $0.pin == pin } }

    private func drawNext() {
        while !waiting.isEmpty {
            let next = waiting.removeFirst()
            if next.layer.drawHeldBack(next.pin) { break }
        }
        if waiting.isEmpty { InkClock.shared.onTick(self, nil) }
    }
}

// MARK: Handing pins to their windows

extension LiveInk {
    /// Puts the pins placed over a menu on the windows under them, and lets the surfaces that kept
    /// them above the menu down.
    func pinOverMenus() {
        guard !overMenus.isEmpty else { return surfaces.forEach { $0.overlay.keepAboveMenus(false) } }
        let held = pinsAfterMenus
        let drawnOver = overMenus.count
        overMenus = []
        pinsAfterMenus = [:]
        let pins = screenMarks.compactMap { mark in held[mark.id].flatMap(windows.target(id:)).map { (mark: mark, target: $0) } }
        let pinned = Set(pins.map(\.mark.id))
        surfaces.forEach { $0.marks.removeAll { pinned.contains($0.id) } }
        handOff(pins)
        surfaces.forEach { $0.overlay.keepAboveMenus(false) }
        showMarks()
        closeEmpty(fade: 0)
        Log.write("[live-ink] pinned \(pins.count) of \(drawnOver) marks placed over a menu")
    }

    /// Puts pins the surfaces draw on the windows under them. Their marks are on the windows from here on, and only
    /// the drawing stays behind, until each hand-off ends.
    func handOff(_ pins: [(mark: Mark, target: LiveWindows.Target)]) {
        for (mark, _) in pins {
            guard let tip = mark.livePin?.tip else { continue }
            surfaces.forEach { $0.overlay.marks.startHandOff(mark.id) }
            handOffs.append(PinHandOff(mark.id, tip: tip) { [weak self] in self?.follow($0) })
        }
        windows.pin(pins)
    }

    /// Keeps the surfaces' copy on the pin as its window moves, until the overlay's copy can take its place.
    private func follow(_ handOff: PinHandOff) {
        guard let onWindow = windows.marks.first(where: { $0.mark.id == handOff.pin }) else { return cancel(handOff) }
        if let tip = onWindow.mark.livePin?.tip {
            let offset = CGPoint(x: tip.x - handOff.tip.x, y: tip.y - handOff.tip.y)
            surfaces.forEach { $0.overlay.marks.moveHandedOff(handOff.pin, by: offset) }
        }
        if handOff.isOver || !onWindow.shown { return end(handOff) }
        let crossing = handOff.crossing
        guard crossing.window > 0 else { return }
        windows.marksLayers.forEach { $0.showHeldBack(handOff.pin, at: crossing.window) }
        surfaces.forEach { $0.overlay.marks.showHandedOff(handOff.pin, at: crossing.surface) }
    }

    private func end(_ handOff: PinHandOff) {
        forget(handOff)
        windows.marksLayers.forEach { $0.reveal(handOff.pin) }
        surfaces.forEach { $0.overlay.endHandOff(handOff.pin, fading: false) }
        closeEmpty(fade: LiveMarksLayer.removalFade)
    }

    /// The pin left its window: the copy that can be seen fades out, unless its surface draws the pin again.
    private func cancel(_ handOff: PinHandOff) {
        forget(handOff)
        surfaces.forEach { $0.overlay.endHandOff(handOff.pin, fading: true) }
        closeEmpty(fade: LiveMarksLayer.removalFade)
    }

    func cancelHandOffs() { handOffs.forEach(cancel) }

    private func forget(_ handOff: PinHandOff) {
        handOff.stop()
        handOffs.removeAll { $0 === handOff }
    }
}
