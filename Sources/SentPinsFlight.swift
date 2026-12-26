import CoreGraphics

/// How a sent comment's pins look at one moment: in the air, or melted into one pin on the corner of their card.
struct SentPinsLook: Equatable {
    /// The number on the pin on the card: the first pin's own, and then how many there are.
    struct Count: Equatable {
        var number: Int
        var centre: CGPoint
        var opacity: CGFloat
        /// The share of its size it has.
        var size: CGFloat
    }

    /// A pin in the air. Each lies over the pins that land before it.
    struct Flyer: Equatable {
        var body: PinGel.Shape
        var opacity: CGFloat = 1
        /// The opacity of its number.
        var number: CGFloat
    }

    /// The areas' outlines, under the pins.
    var outlines: [PinGel.Shape] = []
    var outlined: CGFloat = 1
    /// The pin on the card, and then those that melt into it.
    var melted: [PinGel.Shape]
    var count: Count?
    /// By their places in number order.
    var flyers: [Int: Flyer] = [:]

    /// Without the pins and the outlines that draw nothing in `area`.
    @MainActor func meeting(_ area: CGRect) -> SentPinsLook {
        let reached = area.insetBy(dx: -PinGel.lightMargin, dy: -PinGel.lightMargin)
        var look = self
        look.outlines.removeAll { !$0.rect.intersects(reached) }
        look.flyers = flyers.filter { $0.value.body.rect.intersects(reached) }
        if !melted.contains(where: { $0.rect.intersects(reached) }) { (look.melted, look.count) = ([], nil) }
        return look
    }

    /// The pin on the card `size` of its size, out of `tip`.
    func grown(to size: CGFloat, from tip: CGPoint) -> SentPinsLook {
        guard size < 1 else { return self }
        func placed(_ point: CGPoint) -> CGPoint { CGPoint(x: tip.x + (point.x - tip.x) * size, y: tip.y + (point.y - tip.y) * size) }
        var look = self
        for index in melted.indices {
            let rect = melted[index].rect
            look.melted[index].rect = CGRect(origin: placed(rect.origin), size: CGSize(width: rect.width * size, height: rect.height * size))
            look.melted[index].radius *= size
            look.melted[index].sharpRadius *= size
            look.melted[index].dome *= size
        }
        if let count { look.count = Count(number: count.number, centre: placed(count.centre), opacity: count.opacity, size: count.size * size) }
        return look
    }
}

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
    }

    /// In number order. Their places may move while they fly.
    var pins: [Pin]
    /// The pin's tip at the card's corner, and the tint it lands in.
    var landing: CGPoint
    var landingTint: PinGel.Tint
    let style: PinStyle
    let melt: SentPinsMelt
    private(set) var times: SentPinsTimes
    /// What one pin adds to the swell.
    private var swell: CGFloat = 0

    init(_ pins: [Pin], landing: CGPoint, landingTint: PinGel.Tint, style: PinStyle, melt: SentPinsMelt = .springy) {
        self.pins = pins.sorted { $0.number < $1.number }
        self.landing = landing
        self.landingTint = landingTint
        self.style = style
        self.melt = melt
        times = SentPinsTimes([], melt: melt, side: style.side)
        times = SentPinsTimes(paths.map(\.length), melt: melt, side: style.side)
        swell = swellOfEach()
    }

    /// Pins that are where they land.
    init(landed numbers: [Int], at landing: CGPoint, tint: PinGel.Tint, style: PinStyle) {
        self.init(numbers.map { Pin(number: $0, square: .zero, tip: .bottomLeft, area: nil, tint: tint) }, landing: landing, landingTint: tint, style: style)
    }

    /// How long the flight takes, at full motion, until the last pin is in.
    var allIn: Double { times.lands.last ?? 0 }

    /// How long it takes until the pin on the card is still.
    var length: Double { pins.count > 1 ? allIn + melt.settles : allIn }

    // MARK: The way

    /// How long the areas' outlines take to fade as the first pin leaves.
    private static let outlineGoes: Double = 0.22
    /// The share of its way in which a pin turns solid, so it hides the pins it passes over.
    private static let turnsSolid: CGFloat = 0.08

    /// Each pin's way, its middle's.
    var paths: [SentPinsPath] {
        let half = style.side / 2, end = CGPoint(x: landing.x + half, y: landing.y - half)
        let middle = CGPoint(x: pins.reduce(0) { $0 + $1.square.midX } / CGFloat(max(pins.count, 1)),
                             y: pins.reduce(0) { $0 + $1.square.midY } / CGFloat(max(pins.count, 1)))
        // From above the group and most of the way to the card, so they all come down onto it.
        let side = CGVector(dx: (middle.x - end.x) * 0.3, dy: min(middle.y, end.y) - 60 - end.y)
        return pins.map { SentPinsPath(from: CGPoint(x: $0.square.midX, y: $0.square.midY), to: end, side: side) }
    }

    /// How far the pin at `place` still has to go at `time` on its way `length` long.
    func left(_ place: Int, at time: Double, of length: CGFloat) -> CGFloat { times.left(place, at: time, of: length, melt: melt, side: style.side) }

    /// The furthest from straight above the card a pin comes in, in radians, and how far each turns aside from the last.
    private static let furthest: CGFloat = .pi / 2.4
    private static let turnsAside: CGFloat = .pi / 13

    /// How far each pin turns about the pin on the card as it comes near. A few come in much as they fly. Of many, each comes
    /// from another side than the last, so they do not pile up.
    private func turns(_ paths: [SentPinsPath]) -> [CGFloat] {
        let end = CGPoint(x: landing.x + style.side / 2, y: landing.y - style.side / 2), many = min(CGFloat(max(paths.count - 3, 0)) / 3, 1)
        return paths.indices.map { place in
            let near = paths[place].point(0.9)
            guard place > 0, near != end else { return 0 }
            // From straight above the card, clockwise.
            let from = atan2(near.x - end.x, end.y - near.y), aside = place % 2 == 0 ? -Self.turnsAside : Self.turnsAside
            let room = Self.furthest - Self.turnsAside, own = min(max(from, -room), room) + aside
            let round = (CGFloat(place) * 0.618).truncatingRemainder(dividingBy: 1) * 2 - 1
            return own + (round * Self.furthest - own) * many - from
        }
    }

    /// The point `p` of the way along `path`, turned about its end by up to `turn` as it comes near.
    private func point(_ p: CGFloat, along path: SentPinsPath, turn: CGFloat) -> CGPoint {
        let on = path.point(p), end = path.point(1), start = path.point(0)
        let away = CGVector(dx: on.x - end.x, dy: on.y - end.y), far = hypot(start.x - end.x, start.y - end.y)
        let begins = min(8 * style.side, 0.8 * far), whole = min(1.6 * style.side, 0.3 * far)
        let angle = turn * Self.smooth((begins - hypot(away.dx, away.dy)) / max(begins - whole, 1))
        return CGPoint(x: end.x + away.dx * cos(angle) - away.dy * sin(angle), y: end.y + away.dx * sin(angle) + away.dy * cos(angle))
    }

    // MARK: The pin on the card

    /// The share of one pin's size the pin on the card has with `count` comments, larger the more there are.
    static func size(of count: Int) -> CGFloat { 1 + 0.2 * (1 - exp(-CGFloat(max(count - 1, 0)) / 4)) }

    /// How long before a pin is all the way in the pin on the card begins to swell.
    private static let swellsBefore: Double = 0.03

    private func size(at time: Double?) -> CGFloat {
        guard let time else { return Self.size(of: pins.count) }
        return grown(at: time) + swell * swollen(at: time)
    }

    private func grown(at time: Double) -> CGFloat {
        pins.indices.dropFirst().reduce(1) { $0 + (Self.size(of: $1 + 1) - Self.size(of: $1)) * melt.grown(time - times.lands[$1] + Self.swellsBefore) }
    }

    /// The swells that run at `time`, added up. Of many pins only the last sets one off.
    private func swollen(at time: Double) -> CGFloat {
        let swelling = pins.count > 4 ? pins.indices.suffix(1) : pins.indices.dropFirst()
        return swelling.reduce(0) { $0 + melt.swollen(time - times.lands[$1] + Self.swellsBefore) }
    }

    /// So the pin on the card swells as far past the size it settles at with many pins as with a few.
    private func swellOfEach() -> CGFloat {
        guard pins.count > 1 else { return 0 }
        let most = Self.size(of: pins.count) * (1 + melt.swell)
        return stride(from: times.lands[1] - Self.swellsBefore, to: length, by: 1 / 240).reduce(.infinity) { least, time in
            let swells = swollen(at: time)
            return swells > 0.2 ? min(least, (most - grown(at: time)) / swells) : least
        }
    }

    /// How long a number takes to fade as its pin comes near, and how long before the surfaces reach it is gone.
    private static let numberFades: Double = 0.05
    private static let numberIsGone: Double = 0.012

    /// The number at `time`. The first pin's own goes as the second touches it, and the count comes as the last goes in.
    private func count(at time: Double?) -> (number: Int, opacity: CGFloat, size: CGFloat) {
        guard pins.count > 1, let second = times.stretches[1] else { return (pins.first?.number ?? 0, 1, 1) }
        guard let time else { return (pins.count, 1, 1) }
        let touches = second.near + (second.drawn - second.near) * Double((melt.near - melt.touches) / (melt.near - melt.held)), comes = allIn - 0.045
        guard time < comes else {
            let came = Self.smooth(CGFloat((time - comes) / 0.06))
            return (pins.count, came, 0.8 + 0.2 * came)
        }
        return (pins[0].number, 1 - Self.smooth(CGFloat((time - touches + 0.02) / min(0.06, comes - touches + 0.02))), 1)
    }

    // MARK: The look

    /// The pins `time` after the flight began, or landed with nil.
    func look(at time: Double? = nil) -> SentPinsLook {
        let time = time.flatMap { $0 < length ? $0 : nil }
        let side = style.side, half = side / 2, paths = time == nil ? [] : paths, size = size(at: time)
        func body(_ place: Int, _ rect: CGRect, travelled p: CGFloat, tinted: CGFloat) -> PinGel.Shape {
            let pin = pins[place]
            var tint = place == 0 || pin.tint.color != landingTint.color ? landingTint : pin.tint
            tint.deepness = pin.tint.deepness + (landingTint.deepness - pin.tint.deepness) * tinted
            let (sharp, sharpRadius) = tip(of: pin, lands: place == 0, at: p, radius: half)
            return PinGel.Shape(rect: rect, radius: rect.width / 2, sharp: sharp, sharpRadius: sharpRadius, rod: nil, dome: rect.width / 2 * style.gelDome,
                                tint: tint, solid: Self.smooth(p / Self.turnsSolid))
        }
        let left = time.map { left(0, at: $0, of: paths[0].length) } ?? 0, p = time != nil && paths[0].length > 0 ? 1 - left / paths[0].length : 1
        let first = time == nil ? CGPoint(x: landing.x + half, y: landing.y - half) : paths[0].point(p), grown = side * size
        let host = CGRect(x: first.x - half, y: first.y + half - grown, width: grown, height: grown), centre = CGPoint(x: host.midX, y: host.midY)
        let count = count(at: time)
        var look = SentPinsLook(melted: [body(0, host, travelled: p, tinted: p)],
                                count: .init(number: count.number, centre: centre, opacity: count.opacity, size: count.size * size))
        guard let time else { return look }
        look.outlined = 1 - Self.smooth(CGFloat(time / Self.outlineGoes))
        if look.outlined > 0 { look.outlines = pins.compactMap { pin in pin.area.map { .outline($0, width: style.gelRod, tint: pin.tint) } } }
        let turns = turns(paths), unit = side * times.size
        /// The parts of the pin on the card so far, and how much of a part each is yet.
        var parts: [Part] = [Part(middle: centre, radius: grown / 2, share: Self.smooth((1.2 * side - left) / (0.6 * side)))]
        var alone: CGFloat = 1
        for place in pins.indices.dropFirst() {
            let length = paths[place].length, left = self.left(place, at: time, of: length)
            guard left > 0, let stretch = times.stretches[place] else { continue }
            let p = 1 - left / length, near = times.near(place, melt: melt, side: side), on = point(p, along: paths[place], turn: turns[place])
            // The pin on the card grows out of its tip, so its middle moves.
            let drawn = Self.smooth(1 - left / max(near, 1))
            let middle = CGPoint(x: on.x + (centre.x - landing.x - half) * drawn, y: on.y + (centre.y - landing.y + half) * drawn)
            // It gives what is in it to the pin on the card, so it is smaller as it goes in.
            let radius = half * (1 - 0.4 * Self.smooth(1 - left / (0.55 * (side + unit)))) * (1 - (1 - times.size) * Self.smooth((near + 3 * side - left) / (3 * side)))
            let gaps = parts.map { part in
                let gap = hypot(part.middle.x - middle.x, part.middle.y - middle.y) - part.radius - radius
                return (gap: gap, blended: gap + (1 - part.share) * side)
            }
            // One that starts over the card's corner is a part only once it is on its way.
            let leaves = (1 - Self.smooth(p / 0.25)) * side, gap = gaps[0].blended + leaves
            // It reaches for the pin on the card alone, and blends with the others where they meet.
            let others = (gaps.dropFirst().map(\.blended).min() ?? .infinity) + leaves, meets = 0.5 * radius
            var shape = body(place, CGRect(x: middle.x - radius, y: middle.y - radius, width: 2 * radius, height: 2 * radius), travelled: p,
                             tinted: min((length - left) / max(length - near * 1.1, 1), 1))
            let share = Self.smooth(max((melt.near * unit - gap) / (0.25 * unit), (meets - others) / meets))
            // It looks the same alone and as a part of the pin on the card where they begin to reach, unless they overlap already.
            let over = share > 0 ? (1 - share) * Self.smooth(-(gaps.map(\.gap).min() ?? 0) / (0.15 * side)) : 1
            if over > 0 {
                look.flyers[place] = .init(body: shape, opacity: over,
                                           number: 1 - Self.smooth(CGFloat((time - stretch.near + Self.numberIsGone + Self.numberFades) / Self.numberFades)))
            }
            guard share > 0 else { continue }
            parts.append(Part(middle: middle, radius: radius, share: share))
            let joined = Self.smooth(melt.joined(at: gap / unit))
            alone *= 1 - joined * Self.smooth(left / (0.9 * side))
            shape.melt = .init(neck: max(melt.reach(gap: gap, radius: radius, side: unit), radius * Self.smooth((meets - others) / (2 * meets))),
                               lightRuns: joined)
            look.melted.append(shape)
        }
        // The light runs on where they join, and is a pin's own again once the last is in.
        for index in look.melted.indices.dropFirst() { look.melted[index].melt?.lightRuns *= 1 - alone }
        if look.melted.count > 1 { look.melted[0].melt = .init() }
        return look
    }

    private struct Part {
        var middle: CGPoint
        var radius: CGFloat
        var share: CGFloat
    }

    /// The pin's tip rounds away as it leaves, and the first one's comes back at the corner of the card.
    private func tip(of pin: Pin, lands: Bool, at p: CGFloat, radius: CGFloat) -> (PinGel.Corner?, CGFloat) {
        let landed = PinGel.Corner.bottomLeft
        if lands, pin.tip == landed { return (landed, 0) }
        let leaves = Self.smooth(p / 0.4), comes = lands ? Self.smooth((p - 0.55) / 0.4) : 0
        if comes > 0 { return (landed, radius * (1 - comes)) }
        return leaves < 1 ? (pin.tip, radius * leaves) : (nil, 0)
    }

    private static func smooth(_ x: CGFloat) -> CGFloat { LiveVeilOpening.smoothstep(x) }

    /// The outline of the pin on the card, which its thinking light laps.
    var teardrop: PinTeardrop {
        PinTeardrop(number: 0, agent: false, tip: landing, orientation: .upRight, side: style.side * Self.size(of: pins.count), style: style)
    }
}
