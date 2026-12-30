import AppKit

/// A new comment's marker on its way from the pointer to its place. Every layer that draws the marker reads the comment's one
/// lift, so its copy on a window looks the same as the one on the screen it takes over from.
///
/// Its springs step on live ink's clock and keep their speed as their targets change. What makes the marker jump, such as a
/// drag that turns out to be a click, is added to the way it still has to go (`place`).
@MainActor
final class PinLift {
    private struct Spring {
        var value: CGFloat
        var target: CGFloat
        var velocity: CGFloat = 0

        var isSettled: Bool { value == target && velocity == 0 }

        mutating func step(_ dt: CFTimeInterval, settling: Double) {
            (value, velocity) = Tween.spring(value: value, velocity: velocity, target: target, settling: settling, dt: dt)
            if Tween.settled(value: value, velocity: velocity, target: target) { (value, velocity) = (target, 0) }
        }
    }

    private static var going: [Pin.ID: PinLift] = [:]

    static func of(_ id: Pin.ID) -> PinLift? { going[id] }

    let id: Pin.ID
    /// The marker's side at the start and in its place, pt.
    private let from: CGFloat, whole: CGFloat
    /// How far it has grown, 0 to 1.
    private var way = Spring(value: 0, target: 0)
    /// From its place to where it is drawn.
    private var x: Spring, y: Spring
    /// Whether it has left the pointer's marker behind, so that one is out of sight.
    private var isPointerBare: Bool
    /// The refreshes it still waits for that, once it is to grow. A window server that takes longer must not hold the marker up.
    private var waits = 2
    private var grows = false
    /// From the pointer to the marker's place, as last told.
    private var fromPointer = CGVector.zero
    private var last: CFTimeInterval?
    private var watchers: [ObjectIdentifier: () -> Void] = [:]
    private let meter = FrameMeter("PinLift", by: .refresh)

    /// A marker that covers the pointer's own, at `pointer`, whose size macOS multiplies by `scale`.
    static func offPointer(_ id: Pin.ID, at pointer: CGPoint, scale: CGFloat, whole: CGFloat) -> PinLift {
        // The window server draws the pointer on whole points.
        let drawnAt = CGPoint(x: pointer.x.rounded(.down), y: pointer.y.rounded(.down)), toTip = PinPointerMarker.toTip
        let offset = CGVector(dx: drawnAt.x - pointer.x + toTip.dx * scale, dy: drawnAt.y - pointer.y + toTip.dy * scale)
        return PinLift(id, from: PinPointerMarker.side * scale, whole: whole, offset: offset, isPointerBare: false)
    }

    /// A marker that grows out of its tip, from `from` pt, as the pointer carried none.
    @discardableResult
    static func fromTip(_ id: Pin.ID, from: CGFloat, whole: CGFloat) -> PinLift {
        PinLift(id, from: from, whole: whole, offset: .zero, isPointerBare: true)
    }

    private init(_ id: Pin.ID, from: CGFloat, whole: CGFloat, offset: CGVector, isPointerBare: Bool) {
        self.id = id
        self.from = from
        self.whole = max(whole, 1)
        self.isPointerBare = isPointerBare
        x = Spring(value: offset.dx, target: offset.dx)
        y = Spring(value: offset.dy, target: offset.dy)
        meter.use(screenRate: (NSScreen.main ?? NSScreen.screens.first)?.maximumFramesPerSecond ?? 60)
        // One press at a time, so a lift that never grew is an earlier press's.
        Self.going = Self.going.filter { $0.value.grows }
        Self.going[id] = self
    }

    // MARK: How it is drawn

    /// The share of its whole size.
    var size: CGFloat { way.value == 1 ? 1 : (from + (whole - from) * way.value) / whole }
    /// The share of its width the area's outline has.
    var outline: CGFloat { min(max(way.value, 0), 1) }
    var offset: CGVector { CGVector(dx: x.value, dy: y.value) }

    // MARK: Where it goes

    /// The marker's place is `tip`, and the pointer at `pointer`. The marker goes with the hand at once. Any other change of place
    /// it makes up for on its springs.
    func place(_ tip: CGPoint, pointer: CGPoint) {
        let fromPointer = CGVector(dx: tip.x - pointer.x, dy: tip.y - pointer.y)
        let jump = CGVector(dx: fromPointer.dx - self.fromPointer.dx, dy: fromPointer.dy - self.fromPointer.dy)
        self.fromPointer = fromPointer
        guard jump != .zero else { return }
        x.value -= jump.dx
        y.value -= jump.dy
        if grows { tick() }
    }

    func grow() {
        guard !grows else { return }
        grows = true
        tick()
    }

    /// The pointer shows its cross alone from now on.
    func pointerIsBare() { isPointerBare = true }

    /// Its marker is gone.
    static func drop(_ id: Pin.ID) { going[id]?.end() }

    // MARK: Its steps

    /// Calls `step` after each step for `owner`, and once more as the marker has come to rest and `of` no longer knows it.
    func watch(_ owner: AnyObject, _ step: @escaping () -> Void) { watchers[ObjectIdentifier(owner)] = step }

    private func tick() {
        guard last == nil else { return }
        last = CACurrentMediaTime()
        InkClock.shared.onTick(self) { [weak self] in self?.step(at: $0) }
    }

    private func step(at time: CFTimeInterval) {
        guard let last else { return }
        meter.add(time)
        self.last = max(time, last)
        guard isPointerBare || waits <= 0 else {
            waits -= 1
            return
        }
        (way.target, x.target, y.target) = (1, 0, 0)
        let settling = Settings.shared.motionUI.pinBloomDuration, dt = max(time - last, 0)
        way.step(dt, settling: settling)
        x.step(dt, settling: settling)
        y.step(dt, settling: settling)
        if way.isSettled, x.isSettled, y.isSettled { end() } else { watchers.values.forEach { $0() } }
    }

    private func end() {
        InkClock.shared.onTick(self, nil)
        last = nil
        meter.rest()
        if Self.going[id] === self { Self.going[id] = nil }
        watchers.values.forEach { $0() }
        watchers = [:]
    }
}
