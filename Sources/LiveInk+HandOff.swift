import AppKit
import QuartzCore

/// How far a pin has crossed from the surfaces' copy to its window's.
struct PinCrossing {
    /// The first refresh can come before the commit that draws the overlay's copy, and a new window came up as many as
    /// two refreshes after the commit that filled it.
    private static let refreshes = 6
    /// How far the pin may move as its copies cross, in points, as for a sent comment's (`SentPinsCrossing`).
    private static let sways: CGFloat = 0.75

    /// Where the pin was when it last moved.
    private var tip: CGPoint
    private var left = PinCrossing.refreshes
    /// The steps of the `CopyCrossing` taken.
    private var step = 0
    /// The last step has had a refresh of its own to show in.
    private(set) var isOver = false

    init(at tip: CGPoint) { self.tip = tip }

    var onSurface: Float { CopyCrossing(step: step).over }
    var onWindow: Float { CopyCrossing(step: step).under }

    /// One refresh, with the pin at `tip` now. The display can show the two windows' copies of a pin that moves apart, so they
    /// cross only while it stands still. Once it moves, the stronger copy shows alone.
    mutating func refresh(at tip: CGPoint, isDrawnOnWindow: Bool, hasGrown: Bool) {
        let moves = hypot(tip.x - self.tip.x, tip.y - self.tip.y) > Self.sways
        if moves { self.tip = tip }
        if step == CopyCrossing.steps {
            isOver = true
        } else if moves, step > CopyCrossing.steps / 2 {
            step = CopyCrossing.steps
        } else if moves {
            step = 0
            left = Self.refreshes
        } else if left > 0 {
            if isDrawnOnWindow { left -= 1 }
        } else if hasGrown {
            step += 1
        }
    }
}

/// A pin drawn on the screens' surfaces goes onto a window. What the window's overlay draws can reach the
/// display a refresh or two after a change on a surface does, so no one refresh can swap the copies. The surfaces keep
/// theirs up, the only one that can be seen, until the overlay's was drawn all but clear and the marker has stopped growing.
/// Then the two cross in small steps (`PinCrossing`).
@MainActor
final class PinHandOff: NSObject {
    let pin: Mark.ID
    /// Where the surfaces' copy was drawn: the pin's tip, in global top-left points.
    let tip: CGPoint
    private(set) var crossing: PinCrossing
    private var link: ScreenLink?
    private let refreshed: (PinHandOff) -> Void

    init(_ pin: Mark.ID, tip: CGPoint, refreshed: @escaping (PinHandOff) -> Void) {
        self.pin = pin
        self.tip = tip
        self.refreshed = refreshed
        crossing = PinCrossing(at: tip)
        super.init()
        let appKitTip = CGPoint(x: tip.x, y: StateReport.primaryHeight - tip.y)
        link = ScreenLink(self, #selector(refresh)) {
            NSScreen.screens.first { NSMouseInRect(appKitTip, $0.frame, false) } ?? NSScreen.main ?? NSScreen.screens.first
        }
    }

    func cross(at tip: CGPoint) {
        crossing.refresh(at: tip, isDrawnOnWindow: !HeldPins.shared.isWaiting(pin), hasGrown: PinLift.of(pin) == nil)
    }

    func stop() { link?.invalidate() }

    @objc private func refresh() { refreshed(self) }
}

/// Draws the pins held back while another layer shows them, one a refresh in number order: five drawn in one step miss a frame.
/// The first waits for the refreshes in which a comment's field opens, since those have no time to spare.
@MainActor
final class HeldPins {
    static let shared = HeldPins()

    private static let busyRefreshes = 2
    private var waiting: [(pin: Mark.ID, number: Int, layer: LiveMarksLayer)] = []
    private var busyLeft = 0

    private init() {}

    func add(_ pin: Mark.ID, number: Int, on layer: LiveMarksLayer) {
        if waiting.isEmpty { busyLeft = Self.busyRefreshes }
        waiting.insert((pin, number, layer), at: waiting.firstIndex { $0.number > number } ?? waiting.endIndex)
        InkClock.shared.onTick(self) { [weak self] _ in self?.drawNext() }
    }

    func isWaiting(_ pin: Mark.ID) -> Bool { waiting.contains { $0.pin == pin } }

    private func drawNext() {
        guard busyLeft == 0 else {
            busyLeft -= 1
            return
        }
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
            handOff.cross(at: tip)
        }
        let crossing = handOff.crossing
        if crossing.isOver || !onWindow.shown { return endHandOff(handOff) }
        guard !HeldPins.shared.isWaiting(handOff.pin) else { return }
        windows.marksLayers.forEach { $0.showHeldBack(handOff.pin, at: crossing.onWindow) }
        surfaces.forEach { $0.overlay.marks.showHandedOff(handOff.pin, at: crossing.onSurface) }
    }

    func endHandOff(_ handOff: PinHandOff) {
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
