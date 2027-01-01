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
        return (Self.eased(by, from: 0, to: 0.3 * side), stretch)
    }

    // MARK: The look

    /// How long the areas' outlines take to fade as the first pin leaves.
    private static let outlineGoes: Double = 0.22

    /// Pin `place`'s outline with `left` of its light, and with what its box's handles still are of their size.
    private func outline(of place: Int, left: CGFloat) -> [PinGel.Shape] {
        let pin = pins[place], box = boxes.indices.contains(place) ? boxes[place].look : LiveBoxLook()
        guard let area = pin.area else { return [] }
        var line = PinGel.Shape.outline(area, width: style.gelOutline, corner: style.gelOutlineCorner, tint: pin.tint, height: PinHeight.outline(style.elevation))
        line.light = .outline(lit: box.lit * left)
        let share = box.handles * left
        guard share > 0 else { return [line] }
        let corners = [area.minX, area.maxX].flatMap { x in [area.minY, area.maxY].map { CGPoint(x: x, y: $0) } }
        return [line] + corners.flatMap { corner -> [PinGel.Shape] in
            [.handle(at: corner, share: share, glow: LiveBoxLook.handleGlow, style: style, tint: pin.tint, lift: 0), .handleCore(at: corner, share: share, style: style)]
        }
    }

    mutating func stepBoxes(dt: Double) {
        for index in boxes.indices { boxes[index].step(dt: dt, at: .point(.zero), edge: nil) }
    }

    /// The pins `time` after the flight began, or landed with nil.
    func look(at time: Double? = nil) -> SentPinsLook {
        let time = time.flatMap { $0 < length ? $0 : nil }
        let side = style.side, half = side / 2, paths = time == nil ? [] : paths, size = size(at: time), grown = side * size
        func body(_ place: Int, _ middle: CGPoint, radius: CGFloat, tinted: CGFloat) -> PinGel.Shape {
            let pin = pins[place]
            var tint = place == 0 || pin.tint.color != landingTint.color ? landingTint : pin.tint
            tint.ground = pin.tint.ground + (landingTint.ground - pin.tint.ground) * tinted
            return PinGel.Shape(rect: CGRect(x: middle.x - radius, y: middle.y - radius, width: 2 * radius, height: 2 * radius), radius: radius,
                                sharp: time == nil ? .bottomLeft : pin.tip, sharpRadius: PinGel.Shape.tip(of: radius), tint: tint,
                                height: PinHeight.marker(style.elevation, resolved: tint.isResolved) * min(radius / half, 1))
        }
        let count = count(at: time)
        guard let time else {
            let centre = CGPoint(x: landing.x + grown / 2, y: landing.y - grown / 2)
            return SentPinsLook(melted: [body(0, centre, radius: grown / 2, tinted: 1)],
                                count: .init(number: count.number, centre: centre, opacity: count.opacity, size: count.size * size), light: 1)
        }
        let going = going(at: time, along: paths), left = left(0, at: time, along: paths[0]), p = paths[0].length > 0 ? min(1 - left / paths[0].length, 1) : 1
        let (by, stretch) = given(at: time, along: paths)
        // The pin on the card grows out of its tip.
        let centre = CGPoint(x: going[0].middle.x + (grown - side) / 2 + by.dx, y: going[0].middle.y - (grown - side) / 2 + by.dy)
        var host = body(0, centre, radius: grown / 2, tinted: p)
        if time > times.leaves[0] - times.gathers(0) {
            // Its tip is on the card's corner however the others move the rest.
            var (drop, tip) = drop(0, going[0], along: paths[0], at: time, radius: grown / 2,
                                   reaching: reaching(centre, along: paths, at: time, radius: grown / 2))
            drop.stretch = (drop.stretch + stretch).eased(to: Self.longest)
            (host.drop, host.sharpRadius) = (drop, tip)
        }
        var look = SentPinsLook(melted: [host], count: .init(number: count.number, centre: centre, opacity: count.opacity, size: count.size * size),
                                light: springs.light(time - times.lands[0] + springs.lightLead))
        look.outlined = 1 - Self.smooth(CGFloat(time / Self.outlineGoes))
        if look.outlined > 0 { look.outlines = pins.indices.flatMap { outline(of: $0, left: look.outlined) } }
        let unit = side * times.size
        /// The parts of the pin on the card so far, and how much of a part each is yet.
        var parts: [Part] = [Part(middle: centre, radius: grown / 2, stretch: host.drop?.stretch ?? .init(), share: Self.smooth((1.2 * side - left) / (0.6 * side)))]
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
            var shape = body(place, middle, radius: radius, tinted: min((length - left) / max(length - near * 1.1, 1), 1))
            if time > times.leaves[place] - times.gathers(place) {
                var (drop, tip) = drop(place, going[place], along: paths[place], at: time, radius: radius)
                let trails = Self.smooth((left - 0.35 * near) / (0.8 * near))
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
            shape.melt = .init(neck: max(melt.reach(gap: gap, radius: radius, side: unit), radius * Self.smooth((meets - others) / (2 * meets))))
            look.melted.append(shape)
        }
        if look.melted.count > 1 { look.melted[0].melt = .init() }
        look.closeGaps()
        return look
    }

    private struct Part {
        var middle: CGPoint
        var radius: CGFloat
        var stretch: PinStretch
        var share: CGFloat
    }
}
