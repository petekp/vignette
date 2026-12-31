import AppKit

/// A new comment's marker on its way from the pointer to its place. Every layer that draws the marker reads the comment's one
/// lift, so its copy on a window looks the same as the one on the screen it takes over from.
///
/// Its springs step on live ink's clock and keep their speed as their targets change. What makes the marker jump, such as a
/// drag that turns out to be a click, is added to the way it still has to go (`move`). They last until the button is up, since
/// a drag can go over to another side at any time.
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

    /// Whether a comment's marker is still well short of its size.
    static var isOneGrowing: Bool { going.values.contains { $0.way.value < 0.9 } }

    let id: Pin.ID
    /// The marker's side at the start and in its place, pt.
    let from: CGFloat, whole: CGFloat
    /// Whether it begins as the pointer's marker, which is flat and has no number.
    let isOffPointer: Bool
    /// How far it has grown, 0 to 1.
    private var way = Spring(value: 0, target: 0)
    /// From its place to where it is drawn.
    private var x: Spring, y: Spring
    /// Which way its body lies from its tip, in radians, clockwise from the right.
    private var turn: Spring
    private var facing: PinTeardrop.Orientation?
    /// Whether it has left the pointer's marker behind, so that one is out of sight.
    private var isPointerBare: Bool
    /// The refreshes it still waits for that, once it is to grow. A window server that takes longer must not hold the marker up.
    private var waits = 2
    private var grows = false
    /// The button is down.
    private var isHeld = true
    /// From the pointer to the marker's place, as last told.
    private var fromPointer = CGVector.zero
    private var last: CFTimeInterval?
    private var watchers: [ObjectIdentifier: () -> Void] = [:]
    private let meter = FrameMeter("PinLift", by: .refresh)

    /// A marker that covers the pointer's own, at `pointer`, which has `share` of its size and is shown `scale` times as large.
    static func offPointer(_ id: Pin.ID, at pointer: CGPoint, share: CGFloat = 1, scale: CGFloat, whole: CGFloat) -> PinLift {
        // The window server draws the pointer on whole points.
        let drawnAt = CGPoint(x: pointer.x.rounded(.down), y: pointer.y.rounded(.down)), toTip = PinPointerMarker.toTip
        let offset = CGVector(dx: drawnAt.x - pointer.x + toTip.dx * scale, dy: drawnAt.y - pointer.y + toTip.dy * scale)
        return PinLift(id, from: PinPointerMarker.side * scale * share, whole: whole, offset: offset, facing: .upRight, isPointerBare: false)
    }

    /// A marker that grows out of its tip, from `from` pt, as the pointer carried none.
    @discardableResult
    static func fromTip(_ id: Pin.ID, from: CGFloat, whole: CGFloat) -> PinLift {
        PinLift(id, from: from, whole: whole, offset: .zero, facing: nil, isPointerBare: true)
    }

    private init(_ id: Pin.ID, from: CGFloat, whole: CGFloat, offset: CGVector, facing: PinTeardrop.Orientation?, isPointerBare: Bool) {
        self.id = id
        self.from = from
        self.whole = max(whole, 1)
        self.isPointerBare = isPointerBare
        isOffPointer = !isPointerBare
        self.facing = facing
        turn = facing.map { Spring(value: $0.angle, target: $0.angle) } ?? Spring(value: 0, target: 0)
        x = Spring(value: offset.dx, target: offset.dx)
        y = Spring(value: offset.dy, target: offset.dy)
        meter.use(screenRate: (NSScreen.main ?? NSScreen.screens.first)?.maximumFramesPerSecond ?? 60)
        // One press at a time, so another that is held is one whose press never came up.
        Self.going.values.filter(\.isHeld).forEach { $0.end() }
        Self.going[id] = self
    }

    // MARK: How it is drawn

    /// The share of its whole size.
    var size: CGFloat { way.value == 1 ? 1 : (from + (whole - from) * way.value) / whole }
    /// The share of its width the area's outline has.
    var outline: CGFloat { min(max(way.value, 0), 1) }
    /// How strongly the pointer's flat marker shows over the glass one, which is clear at first so that its light comes on slowly.
    var flat: CGFloat { isOffPointer ? 1 - shown(from: 0.08, to: 0.33) : 0 }
    var glass: CGFloat { isOffPointer ? max(shown(from: 0, to: 0.17), Self.allButClear) : 1 }
    var number: CGFloat { isOffPointer ? shown(from: 0.33, to: 0.67) : 1 }
    /// Too faint to change a pixel, and yet drawn, so the glass is ready.
    private static let allButClear: CGFloat = 0.001

    private func shown(from: CGFloat, to: CGFloat) -> CGFloat { min(max((way.value - from) / (to - from), 0), 1) }

    var offset: CGVector { CGVector(dx: x.value, dy: y.value) }
    /// How far it is turned from the way the pointer's marker lies, in radians, clockwise.
    var turned: CGFloat { turn.value - PinTeardrop.Orientation.upRight.angle }
    /// From its tip toward the middle of its body, 1 long.
    var direction: CGVector { CGVector(dx: cos(turn.value), dy: sin(turn.value)) }
    var isInPlace: Bool { way.value == 1 && way.isSettled && x.isSettled && y.isSettled && turn.isSettled }

    // MARK: Where it goes

    /// The marker's place is `tip`, its body lying `facing` from there, and the pointer, which was pressed at `start`, is at
    /// `pointer`. The marker goes with the hand at once. Any other change of place it makes up for on its springs.
    func move(to tip: CGPoint, facing: PinTeardrop.Orientation, pointer: CGPoint, from start: CGPoint) {
        if facing != self.facing {
            let isFirst = self.facing == nil
            self.facing = facing
            turn.target = turn.value + wayRound(to: facing, inward: CGVector(dx: start.x - tip.x, dy: start.y - tip.y))
            if isFirst { turn.value = turn.target }
        }
        let fromPointer = CGVector(dx: tip.x - pointer.x, dy: tip.y - pointer.y)
        let jump = CGVector(dx: fromPointer.dx - self.fromPointer.dx, dy: fromPointer.dy - self.fromPointer.dy)
        self.fromPointer = fromPointer
        x.value -= jump.dx
        y.value -= jump.dy
        if grows, !isInPlace { tick() }
    }

    /// How far to turn: the short way, but over the box for about half a turn. A marker turns that far at an edge of the screen,
    /// and its other way round goes past it.
    private func wayRound(to facing: PinTeardrop.Orientation, inward: CGVector) -> CGFloat {
        let short = remainder(facing.angle - turn.value, 2 * .pi)
        guard abs(short) > 0.75 * .pi else { return short }
        let other = short - copysign(2 * .pi, short)
        func overBox(_ way: CGFloat) -> CGFloat {
            let midway = turn.value + way / 2
            return cos(midway) * inward.dx + sin(midway) * inward.dy
        }
        return overBox(other) > overBox(short) ? other : short
    }

    func grow() {
        guard !grows else { return }
        grows = true
        tick()
    }

    /// The button is up: the marker goes on to its place, and then this is over.
    func letGo() {
        isHeld = false
        if isInPlace { end() } else { grow() }
    }

    /// The pointer shows its cross alone from now on.
    func pointerIsBare() { isPointerBare = true }

    /// Its marker is gone.
    static func drop(_ id: Pin.ID) { going[id]?.end() }

    // MARK: Its steps

    /// The most time one step covers. Opening the comment field can hold a frame up, and the marker then slows, where it would
    /// leap by all it missed.
    static let longestStep: CFTimeInterval = 1.0 / 60

    /// Calls `step` after each step for `owner`, and once more as the marker has come to rest and `of` no longer knows it.
    func watch(_ owner: AnyObject, _ step: @escaping () -> Void) { watchers[ObjectIdentifier(owner)] = step }

    private func tick() {
        guard last == nil else { return }
        last = CACurrentMediaTime()
        InkClock.shared.onTick(self) { [weak self] in self?.step(at: $0) }
    }

    func step(at time: CFTimeInterval) {
        guard let last else { return }
        meter.add(time)
        self.last = max(time, last)
        guard isPointerBare || waits <= 0 else {
            waits -= 1
            return
        }
        (way.target, x.target, y.target) = (1, 0, 0)
        let settling = Settings.shared.motionUI.pinBloomDuration, dt = min(max(time - last, 0), Self.longestStep)
        way.step(dt, settling: settling)
        x.step(dt, settling: settling)
        y.step(dt, settling: settling)
        turn.step(dt, settling: settling)
        guard isInPlace else { return watchers.values.forEach { $0() } }
        if isHeld {
            pause()
            watchers.values.forEach { $0() }
        } else {
            end()
        }
    }

    private func pause() {
        InkClock.shared.onTick(self, nil)
        last = nil
        meter.rest()
    }

    private func end() {
        pause()
        if Self.going[id] === self { Self.going[id] = nil }
        watchers.values.forEach { $0() }
        watchers = [:]
    }
}

extension PinTeardrop.Orientation {
    fileprivate var angle: CGFloat {
        switch self {
        case .downRight: .pi / 4
        case .downLeft: 3 * .pi / 4
        case .upLeft: -3 * .pi / 4
        case .upRight: -.pi / 4
        }
    }
}

extension PinLift {
    /// Turns `body`, whose tip is at `tip`, the way the marker lies now. Answers how far the middle of its head is from where it
    /// would be in its place, which the number moves by.
    func turn(_ body: inout PinGel.Shape, about tip: CGPoint) -> CGVector {
        guard !isInPlace else { return .zero }
        let rest = CGPoint(x: body.rect.midX, y: body.rect.midY), radius = body.radius, toHead = radius * 2.squareRoot()
        let head = CGPoint(x: tip.x + direction.dx * toHead, y: tip.y + direction.dy * toHead)
        let turned = CGVector(dx: head.x - rest.x, dy: head.y - rest.y), toTail = (radius - body.sharpRadius) * 2.squareRoot()
        body.rect = body.rect.offsetBy(dx: turned.dx, dy: turned.dy)
        body.drop = .init(tail: CGVector(dx: -direction.dx * toTail, dy: -direction.dy * toTail))
        return CGVector(dx: turned.dx + offset.dx, dy: turned.dy + offset.dy)
    }
}
