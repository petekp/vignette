import CoreGraphics

/// An unsent live comment as a press finds it: its marker and, on an area, its box.
struct LiveBox: Equatable {
    /// What a press takes hold of.
    enum Part: Hashable {
        case marker
        case inside
        case side(EditorCore.HandlePosition)
    }

    let id: Mark.ID
    var place: Pin.Place
    var marker: CGRect
    /// The window it is on, or nil on the screen itself.
    var window: CGWindowID?
    var isOpen = false
    /// A press inside is the comment's and not the app's.
    var takesInside = false
    var isMovable = true

    static let openLineReach: CGFloat = 6
    static let lineReach: CGFloat = 4
    static let cornerReach: CGFloat = 9
    private static let markerReach = LiveInk.pinReach

    var area: CGRect? {
        if case .area(let frame, _) = place { return frame }
        return nil
    }

    func part(at point: CGPoint) -> Part? {
        let isOnMarker = marker.insetBy(dx: -Self.markerReach, dy: -Self.markerReach).contains(point)
        guard case .area(let area, let tip) = place else { return isOnMarker ? .marker : nil }
        let corners: [EditorCore.HandlePosition] = [.topLeft, .topRight, .bottomLeft, .bottomRight]
        let near = corners.filter { corner in
            let isUnderMarker = isOnMarker && (corner.xSide > 0) == tip.isRight && (corner.ySide > 0) == tip.isBottom
            return !isUnderMarker && Self.distance(point, corner, of: area) <= Self.cornerReach
        }
        if let corner = near.min(by: { Self.distance(point, $0, of: area) < Self.distance(point, $1, of: area) }) { return .side(corner) }
        if isOnMarker { return .marker }
        if let side = side(at: point, of: area) { return .side(side) }
        return takesInside && area.contains(point) ? .inside : nil
    }

    private static func distance(_ point: CGPoint, _ corner: EditorCore.HandlePosition, of area: CGRect) -> CGFloat {
        hypot(point.x - (corner.xSide > 0 ? area.maxX : area.minX), point.y - (corner.ySide > 0 ? area.maxY : area.minY))
    }

    /// The side whose line `point` is on. A small box keeps its middle free to move it by.
    private func side(at point: CGPoint, of area: CGRect) -> EditorCore.HandlePosition? {
        let reach = isOpen ? Self.openLineReach : Self.lineReach
        guard area.insetBy(dx: -reach, dy: -reach).contains(point) else { return nil }
        let across = min(reach, area.width / 4), down = min(reach, area.height / 4)
        let sides: [(EditorCore.HandlePosition, past: CGFloat, within: CGFloat)] = [
            (.left, point.x - area.minX, across), (.right, area.maxX - point.x, across),
            (.top, point.y - area.minY, down), (.bottom, area.maxY - point.y, down),
        ]
        return sides.filter { $0.past <= $0.within }.min { abs($0.past) < abs($1.past) }?.0
    }
}

/// How far each side of a box is from where it belongs.
struct LiveBoxSides: Equatable {
    var left: CGFloat = 0, top: CGFloat = 0, right: CGFloat = 0, bottom: CGFloat = 0

    static let zero = LiveBoxSides()

    init(left: CGFloat = 0, top: CGFloat = 0, right: CGFloat = 0, bottom: CGFloat = 0) {
        (self.left, self.top, self.right, self.bottom) = (left, top, right, bottom)
    }

    /// From `place` to `other`.
    init(from place: Pin.Place, to other: Pin.Place) {
        let a = Self.frame(of: place), b = Self.frame(of: other)
        self.init(left: b.minX - a.minX, top: b.minY - a.minY, right: b.maxX - a.maxX, bottom: b.maxY - a.maxY)
    }

    private static func frame(of place: Pin.Place) -> CGRect {
        switch place {
        case .point(let point): CGRect(origin: point, size: .zero)
        case .area(let frame, _): frame
        }
    }

    static func + (a: LiveBoxSides, b: LiveBoxSides) -> LiveBoxSides { a.with(b, +) }
    static func - (a: LiveBoxSides, b: LiveBoxSides) -> LiveBoxSides { a.with(b, -) }
    static func * (a: LiveBoxSides, by: CGFloat) -> LiveBoxSides { a.with(a) { value, _ in value * by } }

    func with(_ other: LiveBoxSides, _ join: (CGFloat, CGFloat) -> CGFloat) -> LiveBoxSides {
        LiveBoxSides(left: join(left, other.left), top: join(top, other.top), right: join(right, other.right), bottom: join(bottom, other.bottom))
    }

    var largest: CGFloat { max(abs(left), abs(top), abs(right), abs(bottom)) }
}

extension Pin.Place {
    var tip: CGPoint {
        switch self {
        case .point(let point): point
        case .area(let frame, let corner): corner.point(of: frame)
        }
    }

    func moved(by sides: LiveBoxSides) -> Pin.Place {
        switch self {
        case .point(let point): return .point(CGPoint(x: point.x + sides.left, y: point.y + sides.top))
        case .area(let frame, let tip):
            let left = frame.minX + sides.left, top = frame.minY + sides.top
            return .area(CGRect(x: left, y: top, width: max(1, frame.maxX + sides.right - left), height: max(1, frame.maxY + sides.bottom - top)), tip: tip)
        }
    }

    func offsetBy(_ offset: CGVector) -> Pin.Place {
        switch self {
        case .point(let point): .point(point.moved(by: offset))
        case .area(let frame, let tip): .area(frame.offsetBy(dx: offset.dx, dy: offset.dy), tip: tip)
        }
    }
}

/// One drag of a live comment's box. Where the box goes depends only on where the drag began and where the pointer is.
struct LiveBoxDrag: Equatable {
    /// The least a side may come to, and how far a press moves before it is a drag.
    static let smallest: CGFloat = 24
    static let slack: CGFloat = 3
    /// How far a box gives past a limit, however far the hand goes.
    private static let mostGive: CGFloat = 9
    private static let giveOver: CGFloat = 40

    let part: LiveBox.Part
    let start: Pin.Place
    let grab: CGPoint
    /// What the box stays inside. One that began past it, or smaller than the least, may stay as it was.
    let room: CGRect

    /// Where the box goes with the pointer at `point`, and how far past its limits the hand pulls each side.
    func place(at point: CGPoint) -> (place: Pin.Place, give: LiveBoxSides) {
        let by = CGVector(dx: point.x - grab.x, dy: point.y - grab.y)
        switch (start, part) {
        case (.point(let tip), _):
            // A window's last point is one short of its edge.
            let x = Self.limited(by.dx, min(0, room.minX - tip.x), max(0, room.maxX - 1 - tip.x))
            let y = Self.limited(by.dy, min(0, room.minY - tip.y), max(0, room.maxY - 1 - tip.y))
            return moved(x, y)
        case (.area(let area, _), .side(let side)):
            return resized(area, side, by)
        case (.area(let area, _), _):
            let x = Self.limited(by.dx, min(0, room.minX - area.minX), max(0, room.maxX - area.maxX))
            let y = Self.limited(by.dy, min(0, room.minY - area.minY), max(0, room.maxY - area.maxY))
            return moved(x, y)
        }
    }

    private typealias Limited = (value: CGFloat, give: CGFloat)

    private func moved(_ x: Limited, _ y: Limited) -> (Pin.Place, LiveBoxSides) {
        (start.offsetBy(CGVector(dx: x.value, dy: y.value)), LiveBoxSides(left: x.give, top: y.give, right: x.give, bottom: y.give))
    }

    private func resized(_ area: CGRect, _ side: EditorCore.HandlePosition, _ by: CGVector) -> (Pin.Place, LiveBoxSides) {
        let inward = CGSize(width: max(0, area.width - Self.smallest), height: max(0, area.height - Self.smallest))
        let left = Self.limited(by.dx, min(0, room.minX - area.minX), inward.width), right = Self.limited(by.dx, -inward.width, max(0, room.maxX - area.maxX))
        let top = Self.limited(by.dy, min(0, room.minY - area.minY), inward.height), bottom = Self.limited(by.dy, -inward.height, max(0, room.maxY - area.maxY))
        var moved = LiveBoxSides.zero, give = LiveBoxSides.zero
        if side.xSide < 0 { (moved.left, give.left) = left }
        if side.xSide > 0 { (moved.right, give.right) = right }
        if side.ySide < 0 { (moved.top, give.top) = top }
        if side.ySide > 0 { (moved.bottom, give.bottom) = bottom }
        return (start.moved(by: moved), give)
    }

    private static func limited(_ wanted: CGFloat, _ low: CGFloat, _ high: CGFloat) -> Limited {
        let value = min(max(wanted, low), high), past = wanted - value
        guard past != 0 else { return (value, 0) }
        return (value, (past < 0 ? -1 : 1) * mostGive * (1 - exp(-abs(past) / giveOver)))
    }

    /// `place` inside `room`, and no larger than it.
    static func fitted(_ place: Pin.Place, in room: CGRect) -> Pin.Place {
        switch place {
        case .point(let point):
            return .point(CGPoint(x: max(room.minX, min(point.x, room.maxX - 1)), y: max(room.minY, min(point.y, room.maxY - 1))))
        case .area(let area, let tip):
            let size = CGSize(width: min(area.width, room.width), height: min(area.height, room.height))
            let origin = CGPoint(x: max(room.minX, min(area.minX, room.maxX - size.width)), y: max(room.minY, min(area.minY, room.maxY - size.height)))
            return .area(CGRect(origin: origin, size: size), tip: tip)
        }
    }

    /// Where an arrow key puts a box: moved by `by`, or, resizing, with the sides away from its marker moved.
    static func nudged(_ place: Pin.Place, by: CGVector, resizing: Bool, in room: CGRect) -> Pin.Place {
        var part = LiveBox.Part.inside
        if resizing {
            guard case .area(_, let tip) = place else { return place }
            part = .side(by.dx != 0 ? (tip.isRight ? .left : .right) : (tip.isBottom ? .top : .bottom))
        }
        return LiveBoxDrag(part: part, start: place, grab: .zero, room: room).place(at: CGPoint(x: by.dx, y: by.dy)).place
    }
}

/// A value that goes after another on a spring and keeps its speed when that one jumps.
struct LiveBoxSpring: Equatable {
    var value: CGFloat = 0
    var velocity: CGFloat = 0

    mutating func step(to target: CGFloat, over duration: Double, bounce: Double = 0, dt: Double) {
        (value, velocity) = Tween.spring(value: value, velocity: velocity, target: target, omega: Tween.omega(swiftUI: duration), damping: 1 - bounce, dt: dt)
        if abs(value - target) < 0.02, abs(velocity) < 0.5 { (value, velocity) = (target, 0) }
    }

    func isAtRest(at target: CGFloat) -> Bool { value == target && velocity == 0 }
}

/// What is left of a jump of a box's place, each side on a spring of its own.
struct LiveBoxSlip: Equatable {
    static let duration: Double = 0.24
    private var left = LiveBoxSpring(), top = LiveBoxSpring(), right = LiveBoxSpring(), bottom = LiveBoxSpring()

    var sides: LiveBoxSides { LiveBoxSides(left: left.value, top: top.value, right: right.value, bottom: bottom.value) }
    var isAtRest: Bool { [left, top, right, bottom].allSatisfy { $0.isAtRest(at: 0) } }

    /// The box is drawn `sides` further from its place than it was, and moves at `speed`, what was left of the last jump with it.
    mutating func add(_ sides: LiveBoxSides, speed: LiveBoxSides) {
        left.value += sides.left; left.velocity = speed.left
        top.value += sides.top; top.velocity = speed.top
        right.value += sides.right; right.velocity = speed.right
        bottom.value += sides.bottom; bottom.velocity = speed.bottom
    }

    mutating func step(dt: Double) {
        left.step(to: 0, over: Self.duration, dt: dt)
        top.step(to: 0, over: Self.duration, dt: dt)
        right.step(to: 0, over: Self.duration, dt: dt)
        bottom.step(to: 0, over: Self.duration, dt: dt)
    }
}
