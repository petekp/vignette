import CoreGraphics

/// How the flight looks at one moment.
extension SentPinsFlight {
    // MARK: The pin on the card

    /// The share of one pin's size the pin on the card has with `count` comments, larger the more there are.
    static func size(of count: Int) -> CGFloat { 1 + 0.2 * (1 - exp(-CGFloat(max(count - 1, 0)) / 4)) }

    private func size(at time: Double?) -> CGFloat {
        guard let time else { return Self.size(of: pins.count) }
        return grown(at: time) + swell * swollen(at: time)
    }

    private func grown(at time: Double) -> CGFloat {
        pins.indices.dropFirst().reduce(1) { $0 + (Self.size(of: $1 + 1) - Self.size(of: $1)) * melt.grown(time - times.swells($1)) }
    }

    /// The swells that run at `time`, added up. Of many pins only the last sets one off.
    private func swollen(at time: Double) -> CGFloat {
        let swelling = pins.count > 4 ? pins.indices.suffix(1) : pins.indices.dropFirst()
        return swelling.reduce(0) { $0 + melt.swollen(time - times.swells($1)) }
    }

    /// So the pin on the card swells as far past the size it settles at with many pins as with a few.
    func swellOfEach() -> CGFloat {
        guard pins.count > 1 else { return 0 }
        let most = Self.size(of: pins.count) * (1 + melt.swell)
        return stride(from: times.swells(1), to: length, by: 1 / 240).reduce(.infinity) { least, time in
            let swells = swollen(at: time)
            return swells > 0.2 ? min(least, (most - grown(at: time)) / swells) : least
        }
    }

    /// How long a number takes to fade, and how long before the surfaces reach a flying pin's own is gone.
    private static let numberFades: Double = 0.05
    private static let numberIsGone: Double = 0.012

    /// The number at `time`. The first pin's own stays while the others go in, and gives way to the count as the last comes near.
    private func count(at time: Double?) -> (number: Int, opacity: CGFloat, size: CGFloat) {
        guard pins.count > 1, let last = times.stretches[pins.count - 1] else { return (pins.first?.number ?? 0, 1, 1) }
        guard let time else { return (pins.count, 1, 1) }
        guard time < last.near else {
            let came = Self.smooth(CGFloat((time - last.near) / Self.numberFades))
            return (pins.count, came, 0.8 + 0.2 * came)
        }
        return (pins[0].number, 1 - Self.smooth(CGFloat((time - last.near + Self.numberFades) / Self.numberFades)), 1)
    }

    // MARK: The give

    /// How far the pin on the card is moved and how it is stretched by those that come: it reaches for each, and each pushes it on
    /// the way it came.
    private func given(at time: Double, along paths: [SentPinsPath]) -> (by: CGVector, stretch: PinStretch) {
        let side = style.side, isThere = Self.smooth(CGFloat((time - times.lands[0] + 0.05) / 0.08))
        var by = CGVector.zero, stretch = PinStretch()
        for (place, comes) in times.stretches {
            let way = paths[place].lands, touches = comes.touches
            let reaches = Self.smooth(CGFloat((time - touches + 0.09) / 0.07)) * (1 - Self.smooth(CGFloat((time - touches) / 0.05))) * isThere
            let isLast = place == pins.count - 1, share = (isLast ? 1.5 : 1) / (1 + 0.15 * CGFloat(place - 1))
            let pushed = melt.swollen(time - touches) * SentPinsMotion.give * share
            by.dx += way.dx * side * (pushed - SentPinsMotion.reach * reaches)
            by.dy += way.dy * side * (pushed - SentPinsMotion.reach * reaches)
            stretch += PinStretch(SentPinsMotion.reach * reaches - 0.9 * melt.swollen(time - touches + 0.01) * SentPinsMotion.give * share, along: way)
        }
        if pins[0].square != .zero {
            let hit = times.landingSpeed(along: paths[0]) * melt.pushed(time - times.lands[0]) / side
            stretch += PinStretch(-1.1 * hit, along: paths[0].lands)
        }
        return (Self.eased(by, from: 0, to: 0.3 * side), stretch)
    }

    /// The light that crosses the pin on the card once the last is in.
    private func ripple(at time: Double, along paths: [SentPinsPath], radius: CGFloat) -> PinGel.Shape.Drop.Ripple? {
        let share = CGFloat((time - times.swells(pins.count - 1)) / melt.settles)
        guard share > 0, share < 1, let way = paths.last?.lands else { return nil }
        return .init(way: way, strength: 1.1 * pow(sin(.pi * share), 2), place: (2.8 * share - 1.4) * radius)
    }

    // MARK: The look

    /// How long the areas' outlines take to fade as the first pin leaves.
    private static let outlineGoes: Double = 0.22
    /// The share of its way in which a pin turns solid, so it hides the pins it passes over.
    private static let turnsSolid: CGFloat = 0.08

    /// The pins `time` after the flight began, or landed with nil.
    func look(at time: Double? = nil) -> SentPinsLook {
        let time = time.flatMap { $0 < length ? $0 : nil }
        let side = style.side, half = side / 2, paths = time == nil ? [] : paths, size = size(at: time), grown = side * size
        func body(_ place: Int, _ middle: CGPoint, radius: CGFloat, travelled p: CGFloat, tinted: CGFloat) -> PinGel.Shape {
            let pin = pins[place]
            var tint = place == 0 || pin.tint.color != landingTint.color ? landingTint : pin.tint
            tint.deepness = pin.tint.deepness + (landingTint.deepness - pin.tint.deepness) * tinted
            return PinGel.Shape(rect: CGRect(x: middle.x - radius, y: middle.y - radius, width: 2 * radius, height: 2 * radius), radius: radius,
                                sharp: time == nil ? .bottomLeft : pin.tip, sharpRadius: 0, rod: nil, dome: radius * style.gelDome,
                                tint: tint, solid: Self.smooth(p / Self.turnsSolid))
        }
        let count = count(at: time)
        guard let time else {
            let centre = CGPoint(x: landing.x + grown / 2, y: landing.y - grown / 2)
            return SentPinsLook(melted: [body(0, centre, radius: grown / 2, travelled: 1, tinted: 1)],
                                count: .init(number: count.number, centre: centre, opacity: count.opacity, size: count.size * size))
        }
        let going = going(at: time, along: paths), left = left(0, at: time, along: paths[0]), p = paths[0].length > 0 ? 1 - left / paths[0].length : 1
        let (by, stretch) = given(at: time, along: paths)
        // The pin on the card grows out of its tip.
        let centre = CGPoint(x: going[0].middle.x + (grown - side) / 2 + by.dx, y: going[0].middle.y - (grown - side) / 2 + by.dy)
        var host = body(0, centre, radius: grown / 2, travelled: p, tinted: p)
        if time > times.leaves[0] - times.gathers(0) {
            // Once it is there its tip stays where it is on the card however the rest is moved.
            let isThere = time >= times.lands[0], on = isThere ? end : going[0].middle
            let corner = CGVector(dx: landing.x - centre.x + on.x - end.x, dy: landing.y - centre.y + on.y - end.y)
            var (drop, tip) = drop(0, going[0], along: paths[0], at: time, radius: grown / 2, corner: corner)
            drop.stretch = (drop.stretch + stretch).eased(to: Self.longest)
            drop.leans.dx += by.dx / side
            drop.leans.dy += by.dy / side
            drop.ripple = ripple(at: time, along: paths, radius: grown / 2)
            (host.drop, host.sharpRadius) = (drop, tip)
        }
        var look = SentPinsLook(melted: [host], count: .init(number: count.number, centre: centre, opacity: count.opacity, size: count.size * size))
        look.outlined = 1 - Self.smooth(CGFloat(time / Self.outlineGoes))
        if look.outlined > 0 { look.outlines = pins.compactMap { pin in pin.area.map { .outline($0, width: style.gelRod, tint: pin.tint) } } }
        let unit = side * times.size
        /// The parts of the pin on the card so far, and how much of a part each is yet.
        var parts: [Part] = [Part(middle: centre, radius: grown / 2, stretch: host.drop?.stretch ?? .init(), share: Self.smooth((1.2 * side - left) / (0.6 * side)))]
        var alone: CGFloat = 1
        for place in pins.indices.dropFirst() {
            let length = paths[place].length, left = self.left(place, at: time, along: paths[place])
            guard left > 0, let comes = times.stretches[place] else { continue }
            let p = 1 - left / length, near = times.near(place, melt: melt, side: side), on = going[place].middle, end = end
            // The pin on the card moves, and it goes where that is.
            let drawn = Self.smooth(1 - left / max(near, 0.001))
            let middle = CGPoint(x: on.x + (centre.x - end.x) * drawn, y: on.y + (centre.y - end.y) * drawn)
            // It gives what is in it to the pin on the card, so it is smaller as it goes in. One that starts near has its own size first.
            let given = (1 - 0.4 * Self.smooth(1 - left / (0.55 * (side + unit)))) * (1 - (1 - times.size) * Self.smooth((near + 3 * side - left) / (3 * side)))
            let radius = half * (1 - (1 - given) * Self.smooth(p / 0.25))
            var shape = body(place, middle, radius: radius, travelled: p, tinted: min((length - left) / max(length - near * 1.1, 1), 1))
            if time > times.leaves[place] - times.gathers(place) {
                var (drop, tip) = drop(place, going[place], along: paths[place], at: time, radius: radius)
                let alone = Self.smooth((left - near) / side), trails = Self.smooth((left - 0.35 * near) / (0.8 * near))
                drop.leans = CGVector(dx: drop.leans.dx * alone, dy: drop.leans.dy * alone)
                // The tip goes in last.
                drop.tail = CGVector(dx: drop.tail.dx * trails, dy: drop.tail.dy * trails)
                (shape.drop, shape.sharpRadius) = (drop, tip)
            }
            // The first is no part of anything while it is in the air.
            let gaps = parts.enumerated().map { index, part in
                let away = CGVector(dx: part.middle.x - middle.x, dy: part.middle.y - middle.y), apart = max(hypot(away.dx, away.dy), 0.001)
                let way = CGVector(dx: away.dx / apart, dy: away.dy / apart)
                let gap = apart - part.radius * part.stretch.longer(along: way) - radius * (shape.drop?.stretch.longer(along: way) ?? 1)
                return (gap: gap, blended: gap + (1 - part.share) * side * (index == 0 ? 1.5 : 0.15))
            }
            // One that starts over the card's corner is a part only once it is on its way.
            let leaves = (1 - Self.smooth(p / 0.25)) * side, gap = gaps[0].blended + leaves
            // It reaches for the pin on the card alone, and blends with the others where they meet.
            let others = (gaps.dropFirst().map(\.blended).min() ?? .infinity) + leaves, meets = 0.5 * radius
            let share = Self.smooth(max((melt.near * unit - gap) / (0.25 * unit), (meets - others) / meets))
            // It looks the same alone and as a part of the pin on the card where they begin to reach, unless they overlap already.
            let over = share > 0 ? (1 - share) * Self.smooth(-(gaps.map(\.gap).min() ?? 0) / (0.15 * side)) : 1
            if over > 0 {
                let comesNear = Self.smooth(CGFloat((time - comes.near + Self.numberIsGone + Self.numberFades) / Self.numberFades))
                let meetsGel = Self.smooth(((gaps.map(\.blended).min() ?? .infinity) + leaves - 0.15 * side) / (0.4 * side))
                look.flyers[place] = .init(body: shape, opacity: over, number: min(1 - comesNear, meetsGel))
            }
            guard share > 0 else { continue }
            parts.append(Part(middle: middle, radius: radius, stretch: shape.drop?.stretch ?? .init(), share: share))
            // The gap closes within a frame or two when the pins are small, and the light takes longer than that.
            let joined = Self.smooth(melt.joined(at: gap / unit)) * Self.smooth(CGFloat((time - comes.touches) / Self.lightJoins))
            alone *= 1 - joined * Self.smooth(left / (0.9 * side))
            shape.melt = .init(neck: max(melt.reach(gap: gap, radius: radius, side: unit), radius * Self.smooth((meets - others) / (2 * meets))),
                               lightRuns: joined)
            look.melted.append(shape)
        }
        // The light runs on where they join, and is a pin's own again once the last is in.
        for index in look.melted.indices.dropFirst() { look.melted[index].melt?.lightRuns *= 1 - alone }
        if look.melted.count > 1 { look.melted[0].melt = .init() }
        look.closeGaps()
        return look
    }

    /// How long the light of a pin and the one on the card take to become one, s.
    private static let lightJoins: Double = 0.05

    private struct Part {
        var middle: CGPoint
        var radius: CGFloat
        var stretch: PinStretch
        var share: CGFloat
    }

    /// The outline of the pin on the card, which its thinking light laps.
    var teardrop: PinTeardrop {
        PinTeardrop(number: 0, agent: false, tip: landing, orientation: .upRight, side: style.side * Self.size(of: pins.count), style: style)
    }
}
