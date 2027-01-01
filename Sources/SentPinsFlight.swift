import CoreGraphics

/// A sent comment's pins on their way from where they were on the screen to the corner of the comment's card, as a
/// function of time, so it can be played backwards. Each flies its own way from its own place (`SentPinsPath`). They
/// land in number order and melt into one pin. All in one set of points with y down.
struct SentPinsFlight: Equatable {
    struct Pin: Equatable {
        var number: Int
        var square: CGRect
        /// The corner its tip is at.
        var tip: PinGel.Corner
        var area: CGRect?
        var tint: PinGel.Tint

        var middle: CGPoint { CGPoint(x: square.midX, y: square.midY) }
        /// From its middle to its tip.
        var toTip: CGVector { SentPinsFlight.toTip(tip, side: square.width) }

        mutating func move(from: CGPoint, to: CGPoint) { square = square.offsetBy(dx: to.x - from.x, dy: to.y - from.y) }
    }

    static func toTip(_ corner: PinGel.Corner, side: CGFloat) -> CGVector {
        let (right, down) = switch corner {
        case .topLeft: (false, false)
        case .topRight: (true, false)
        case .bottomRight: (true, true)
        case .bottomLeft: (false, true)
        }
        return CGVector(dx: right ? side / 2 : -side / 2, dy: down ? side / 2 : -side / 2)
    }

    /// In number order. Their places may move while they fly.
    var pins: [Pin]
    /// The pin's tip at the card's corner, and the tint it lands in.
    var landing: CGPoint
    var landingTint: PinGel.Tint
    /// How each pin's box moved as the pins left. Its light and its handles go on to nothing with its outline.
    var boxes: [LiveBoxMotion] = []
    let style: PinStyle
    let melt: SentPinsMelt
    let springs: SentPinsLanding
    let leaving: SentPinsLeaving
    /// The screen and the card the pins fly round.
    let room: SentPinsMotion.Room
    /// Each pin's way from where it was as the flight was planned to where the card was.
    private var planned: [SentPinsPath] = []
    private(set) var times: SentPinsTimes
    /// What one pin adds to the swell.
    private(set) var swell: CGFloat = 0
    /// How long it takes until the pin on the card is still.
    private(set) var length: Double = 0

    init(_ pins: [Pin], landing: CGPoint, landingTint: PinGel.Tint, style: PinStyle, in room: SentPinsMotion.Room = .init(), melt: SentPinsMelt = .springy,
         springs: SentPinsLanding = .standard, leaving: SentPinsLeaving = .standard) {
        let pins = pins.sorted { $0.number < $1.number }
        self.pins = pins
        self.landing = landing
        self.landingTint = landingTint
        self.style = style
        self.melt = melt
        self.springs = springs
        self.leaving = leaving
        self.room = room
        let end = CGPoint(x: landing.x + style.side / 2, y: landing.y - style.side / 2)
        var sides = SentPinsMotion.sides(of: pins.map(\.middle), to: end, in: room, side: style.side)
        let count = CGFloat(max(pins.count, 1))
        let company = CGPoint(x: pins.reduce(0) { $0 + $1.square.midX } / count, y: pins.reduce(0) { $0 + $1.square.midY } / count)
        // Only the first may go round the card, so no two are behind it at once.
        let round = SentPinsMotion.circle(from: pins.first?.middle, to: end, in: room, leaving, pin: style.side)
        if let round { sides[0] = atan2(-round.lands.dy, -round.lands.dx) }
        let comesFrom = sides
        func way(_ place: Int, bow: CGFloat) -> SentPinsPath {
            if place == 0, let round { return round }
            return SentPinsMotion.path(from: pins[place].middle, to: end, side: comesFrom[place], bow: bow, leads: place == 0, company: company, in: room, pin: style.side)
        }
        planned = pins.indices.map { way($0, bow: 0) }
        times = SentPinsTimes(planned, sides: sides, leaving: leaving, melt: melt, landing: springs, side: style.side)
        // They leave only for a card that has a place, so they are not kept clear of each other before that.
        let canLeave = room.card != nil && pins.contains { $0.square != .zero }
        if canLeave { keepClear(sides, way) }
        let areThere = pins.allSatisfy { $0.square == .zero }
        length = areThere ? allIn : max(times.settled(along: planned[0], to: end, by: springs, side: style.side), pins.count > 1 ? times.swells(pins.count - 1) + melt.settles : 0)
        swell = swellOfEach()
    }

    /// Each pin takes the curve on which it stays clearest of the others, those that still wait at their own places too.
    private mutating func keepClear(_ sides: [CGFloat], _ way: (_ place: Int, _ bow: CGFloat) -> SentPinsPath) {
        let step = 1.0 / 90, side = style.side, near = 1.6 * side, melts = 1.5 * side, dear: CGFloat = 0.03, melt = melt, springs = springs, leaving = leaving
        // Counted from the first pin's landing. Another curve changes when its own pin leaves and nothing else.
        let from = Int(-0.8 / step), to = Int(0.45 / step)
        // Where a pin is once it is near the pin on the card, so that no distance to it counts.
        let gone = CGPoint(x: CGFloat.nan, y: .nan)
        func places(_ place: Int, _ path: SentPinsPath, _ times: SentPinsTimes) -> [CGPoint] {
            let start = path.point(0), leaves = times.leaves[place], lands = times.lands[0], length = path.length
            return (from...to).map { index in
                let time = lands + Double(index) * step
                guard time > leaves else { return start }
                let left = times.left(place, at: time, along: path, melt: melt, landing: springs, side: side)
                return left > melts ? path.point(1 - left / length) : gone
            }
        }
        var all = pins.indices.map { places($0, planned[$0], times) }
        for place in pins.indices {
            var best: (cost: CGFloat, path: SentPinsPath, times: SentPinsTimes, places: [CGPoint])?
            for bow in place == 0 && planned[0].front > 0 ? [0] : SentPinsMotion.bows {
                let least = dear * abs(bow), most = best?.cost ?? .infinity
                if least >= most { break }
                let path = way(place, bow)
                planned[place] = path
                let times = SentPinsTimes(planned, sides: sides, leaving: leaving, melt: melt, landing: springs, side: side), own = places(place, path, times)
                var cost = least
                for other in pins.indices where other != place && cost < most {
                    for (one, two) in zip(own, all[other]) {
                        let dx = one.x - two.x, dy = one.y - two.y
                        guard abs(dx) < near, abs(dy) < near else { continue }
                        let over = max(1 - hypot(dx, dy) / near, 0)
                        cost += over * over
                    }
                }
                if cost < most { best = (cost, path, times, own) }
                if cost <= least { break }
            }
            guard let best else { continue }
            planned[place] = best.path
            times = best.times
            all[place] = best.places
        }
    }

    /// Pins that are where they land.
    init(landed numbers: [Int], at landing: CGPoint, tint: PinGel.Tint, style: PinStyle) {
        self.init(numbers.map { Pin(number: $0, square: .zero, tip: .bottomLeft, area: nil, tint: tint) }, landing: landing, landingTint: tint, style: style)
    }

    /// How long the flight takes, at full motion, until the last pin is in.
    var allIn: Double { times.lands.last ?? 0 }

    // MARK: The way

    /// The middle of the pin on the card, while it has one pin's size.
    var end: CGPoint { CGPoint(x: landing.x + style.side / 2, y: landing.y - style.side / 2) }

    /// Each pin's way, its middle's. Its ends move with the pin's place and the card, and the rest of it goes along, so no pin jumps.
    var paths: [SentPinsPath] { zip(pins, planned).map { $1.moved(from: $0.middle, to: end) } }

    /// How far the pin at `place` still has to go at `time` along its `path`.
    func left(_ place: Int, at time: Double, along path: SentPinsPath) -> CGFloat {
        times.left(place, at: time, along: path, melt: melt, landing: springs, side: style.side)
    }

    /// Whether the first pin is behind the card's plane at `time`, on a way round the card.
    func isBehind(at time: Double) -> Bool {
        let path = paths.first
        guard let path, path.front > 0, path.length > 0 else { return false }
        return 1 - left(0, at: time, along: path) / path.length < path.front
    }

    /// How drawn together the pin at `place` is before it leaves, 0 to 1.
    func gathered(_ place: Int, at time: Double) -> CGFloat {
        let leaves = times.leaves[place], takes = times.gathers(place), waited = (takes - SentPinsMotion.gathers) / (SentPinsMotion.longestGather - SentPinsMotion.gathers)
        return Self.smooth(CGFloat((time - leaves + takes) / takes)) * (1 - Self.smooth(CGFloat((time - leaves) / (SentPinsMotion.gathers * 1.2)))) * (1 + 0.6 * CGFloat(waited))
    }

    /// Where each pin's middle is at `time`. Those in the air give way to each other.
    private func middles(at time: Double, along paths: [SentPinsPath]) -> [CGPoint] {
        let side = style.side
        var free: [CGFloat] = [], across: [CGVector] = [], there: [CGFloat] = []
        var places = paths.indices.map { place -> CGPoint in
            let path = paths[place], left = left(place, at: time, along: path), p = path.length > 0 ? 1 - left / path.length : 1
            // One with a short way to go keeps to it.
            free.append(Self.smooth(p / 0.25) * Self.smooth((left - side) / (1.4 * side)) * Self.smooth((path.length / side - 4) / 8))
            there.append(Self.smooth((left - side) / (1.4 * side)))
            let sprung = place == 0 ? landingBody(at: time, along: path) : nil
            var at = sprung ?? path.point(p)
            let (before, after) = (path.point(max(p - 0.02, 0)), path.point(min(p + 0.02, 1))), long = max(hypot(after.x - before.x, after.y - before.y), 0.001)
            across.append(CGVector(dx: (before.y - after.y) / long, dy: (after.x - before.x) / long))
            let back = gathered(place, at: time) * SentPinsMotion.back * side
            at.x -= path.leaves.dx * back
            at.y -= path.leaves.dy * back
            return at
        }
        let own = places
        for one in own.indices where free[one] > 0 {
            for other in own.indices where other != one && there[other] > 0 {
                let away = CGVector(dx: own[one].x - own[other].x, dy: own[one].y - own[other].y), apart = hypot(away.dx, away.dy)
                guard apart < Self.keepsApart * side else { continue }
                // Only aside, so none is slowed or held back.
                let push = 0.4 * side * (1 - Self.smooth(apart / (Self.keepsApart * side))) * free[one] * there[other] / hypot(apart, side / 2)
                let aside = (away.dx * across[one].dx + away.dy * across[one].dy) * push
                places[one].x += across[one].dx * aside
                places[one].y += across[one].dy * aside
            }
        }
        return places
    }

    /// Where the first pin is once the landing's springs have it, nil before that. It keeps the speed it had in each direction.
    private func landingBody(at time: Double, along path: SentPinsPath) -> CGPoint? {
        guard let caught = times.caught, time > caught.at else { return nil }
        let was = caught.place(along: path, from: end), after = time - caught.at
        return CGPoint(x: end.x + springs.body(from: was.from.dx, speed: was.speed.dx, after: after), y: end.y + springs.body(from: was.from.dy, speed: was.speed.dy, after: after))
    }

    /// Whether every pin is in, and is less than a point from where it was 2 refreshes before.
    func isAllButStill(at time: Double) -> Bool {
        guard time >= allIn else { return false }
        let paths = paths
        return zip(middles(at: time, along: paths), middles(at: time - 2.0 / 60, along: paths)).allSatisfy { hypot($0.x - $1.x, $0.y - $1.y) < 1 }
    }

    /// How near two pins in the air come before they give way, in sides of a pin.
    private static let keepsApart: CGFloat = 2.4

    /// How a pin moves at one moment.
    struct Going {
        var middle: CGPoint
        /// In pt a second.
        var speed: CGVector
        /// From the middle to where it was a little before.
        var trail: CGVector
    }

    func going(at time: Double, along paths: [SentPinsPath]) -> [Going] {
        let step = SentPinsMotion.trails / 2, shares: [CGFloat] = [0.35, 0.3, 0.2, 0.15]
        let past = (0...shares.count).map { middles(at: time - Double($0) * step, along: paths) }, second = CGFloat(step)
        return paths.indices.map { place in
            let now = past[0][place], one = past[1][place]
            let trail = shares.indices.reduce(into: CGVector.zero) {
                $0.dx += shares[$1] * (past[$1 + 1][place].x - now.x)
                $0.dy += shares[$1] * (past[$1 + 1][place].y - now.y)
            }
            return Going(middle: now, speed: CGVector(dx: (now.x - one.x) / second, dy: (now.y - one.y) / second), trail: trail)
        }
    }

    /// A pin reaching the card, or the pin on it.
    struct Hit: Equatable {
        /// How fast it came in, before the landing slowed it, in pt a second at full motion, with y down.
        var velocity: CGVector
        /// As a share of a whole pin's. One that comes smaller weighs less.
        var weight: Double
    }

    /// The most speed a pin brings, in pt a second, so one from across the screen doesn't throw the card.
    private static let fastest: CGFloat = 1500

    /// The pins that touch the card, or the pin on it, after `before` and no later than `now`.
    func hits(after before: Double, by now: Double) -> [Hit] {
        let touching = pins.indices.filter { place in
            let touches = times.touches(place)
            return touches > before && touches <= now
        }
        guard !touching.isEmpty else { return [] }
        let paths = paths
        return touching.map { place in
            let velocity = going(at: times.comesIn(place), along: paths)[place].speed
            return Hit(velocity: Self.eased(velocity, from: 0, to: Self.fastest), weight: place == 0 ? 1 : Double(times.size * times.size))
        }
    }

    static func smooth(_ x: CGFloat) -> CGFloat { LiveVeilOpening.smoothstep(x) }
}
