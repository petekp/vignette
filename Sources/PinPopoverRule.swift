import CoreGraphics

/// Finds the comment's place (`PinPopoverPlace`, `docs/rules/pin-popover-place.md`). Every candidate gets a
/// cost, a list compared from its first number on, and the least cost wins. What a place covers changes
/// evenly between the places where one of its edges meets something, so only those are tried.
struct PinPopoverRule {
    typealias Side = PinPopoverPlace.Side
    /// A cost, its most important number first and zeros after its last.
    typealias Cost = SIMD16<Double>

    /// Two lengths nearer than this are the same.
    static let near: CGFloat = 1e-6

    let metrics: PinPopoverPlace.Metrics
    let around: PinPopoverPlace.Surroundings
    private let paddedBlocks: [CGRect]
    private let innerScreen: CGRect

    init(_ metrics: PinPopoverPlace.Metrics, around: PinPopoverPlace.Surroundings) {
        self.metrics = metrics
        self.around = around
        let gap = metrics.gap
        paddedBlocks = around.blocks.map { $0.insetBy(dx: -gap, dy: -gap) }
        innerScreen = around.screen.insetBy(dx: gap, dy: gap)
    }

    /// Where the comment opens, or nil while its pin is out of view.
    func open(_ wanted: PinPopoverPlace.Wanted) -> PinPopoverPlace? {
        var best: Opening?
        for off in tipOffsets {
            for side in Side.allCases {
                guard let found = opening(on: side, off: off, wanted, under: best?.cost) else { continue }
                if best.map({ found.cost.isLess(than: $0.cost) }) ?? true { best = found }
            }
            guard let best, best.cost[0] + best.cost[1] >= Self.near else { break }
        }
        return best?.place
    }

    /// Where a comment at `was` goes after a change. It keeps its side and its home along the arrow while
    /// they are clear. Right and left of its pin it slides up or down, then gets shorter. Under and over its
    /// pin it gets shorter first, since a slide there carries the field sideways. It changes sides only when
    /// its own has no clear place left for one comment and the field.
    func follow(_ wanted: PinPopoverPlace.Wanted, from was: PinPopoverPlace) -> PinPopoverPlace? {
        guard arrowTip(was.side, off: 0) != nil else { return nil }
        let readable = readable(wanted), height = min(wanted.height, max(was.cap, readable))
        var best: Opening?
        for off in tipOffsets {
            guard let tip = arrowTip(was.side, off: off) else { continue }
            for now in heights(on: was.side, tip: tip, wanted: height, clearing: nil) {
                for along in places(on: was.side, tip: tip, height: now, first: was.home) {
                    let body = metrics.body(was.side, tip: tip, along: along, height: now)
                    let gap = was.opensClose ? 0 : crowding(body), moved = abs(along - was.home), cut = height - now
                    var cost = Cost()
                    cost[0] = covering(body)
                    cost[1] = max(0, readable - now)
                    cost[2] = gap
                    cost[3] = was.side.isBeside ? cut : moved
                    cost[4] = was.side.isBeside ? moved : cut
                    if let best, !cost.isLess(than: best.cost) { continue }
                    best = Opening(place: PinPopoverPlace(side: was.side, tip: tip, along: along, height: now, home: was.home,
                                                          opensClose: was.opensClose, cap: was.cap), cost: cost)
                }
            }
            if let best, best.cost[0] + best.cost[1] < Self.near { return best.place }
        }
        return open(wanted)
    }

    private struct Opening {
        let place: PinPopoverPlace
        let cost: Cost
    }

    // MARK: The arrow's tip

    /// Places for the tip along the teardrop's side, the middle first. The others are for a teardrop in a
    /// corner of the view, where a comment on the middle has no clear place.
    private var tipOffsets: [CGFloat] {
        [0] + stride(from: 1, through: max(1, (around.teardrop.width / 2 + Self.near).rounded(.down)), by: 1).flatMap { [$0, -$0] }
    }

    /// Where the tip goes on `side` of the teardrop, `off` from the middle of the part of that side in view.
    /// Nil once the pin's own point is out of view, or where the frame has cut the teardrop away.
    func arrowTip(_ side: Side, off: CGFloat) -> CGPoint? {
        guard around.showsPin else { return nil }
        let square = around.teardrop, frame = around.frame, radius = square.width / 2
        let isBeside = side.isBeside, middle = isBeside ? square.midY : square.midX, across = isBeside ? square.midX : square.midY
        let from = isBeside ? max(square.minY, frame.minY) : max(square.minX, frame.minX)
        let to = isBeside ? min(square.maxY, frame.maxY) : min(square.maxX, frame.maxX)
        let along = (from + to) / 2 + off, offMiddle = along - middle
        guard along >= from - Self.near, along <= to + Self.near else { return nil }
        let bodyIsRight = around.orientation == .upRight || around.orientation == .downRight
        let bodyIsAbove = around.orientation == .upRight || around.orientation == .upLeft
        // The teardrop is square in the quarter toward its tip, and round elsewhere.
        func isSquare(near side: Side) -> Bool {
            switch side {
            case .right, .left: (side == .left) == bodyIsRight && (offMiddle > 0) == bodyIsAbove
            case .under, .over: (side == .under) == bodyIsAbove && (offMiddle < 0) == bodyIsRight
            }
        }
        let reach = isSquare(near: side) ? radius : max(0, radius * radius - offMiddle * offMiddle).squareRoot()
        let forward: CGFloat = side == .right || side == .under ? 1 : -1, edge = across + forward * reach
        let at = isBeside ? edge.clamped(frame.minX, frame.maxX) : edge.clamped(frame.minY, frame.maxY)
        // Where the frame cuts the outline, the teardrop itself has to reach the frame's edge there.
        let pulledIn = (edge - at) * forward
        let sideOfCut: Side = isBeside ? (at < across ? .left : .right) : (at > across ? .under : .over)
        let isOnTeardrop = isSquare(near: sideOfCut) || hypot(at - across, offMiddle) <= radius + Self.near
        guard pulledIn >= -Self.near, isOnTeardrop else { return nil }
        return isBeside ? CGPoint(x: at, y: along) : CGPoint(x: along, y: at)
    }

    /// The tip on `side` of the teardrop nearest to `point`.
    func arrowTip(_ side: Side, nearest point: CGPoint) -> CGPoint? {
        tipOffsets.compactMap { arrowTip(side, off: $0) }.min { hypot($0.x - point.x, $0.y - point.y) < hypot($1.x - point.x, $1.y - point.y) }
    }

    // MARK: What to try

    /// Tall enough for one three-line comment and the field as it is now.
    private func readable(_ wanted: PinPopoverPlace.Wanted) -> CGFloat {
        min(wanted.height, metrics.roomy - (wanted.grown - wanted.height))
    }

    /// The heights to try on `side`: whole, or as tall as the room to the screen's edge, to a block or to
    /// `area`, the gap from it or right up to it. Never shorter than the field.
    private func heights(on side: Side, tip: CGPoint, wanted height: CGFloat, clearing area: CGRect?) -> [CGFloat] {
        let least = min(height, metrics.fieldOnly)
        var found: [CGFloat] = []
        func add(_ room: CGFloat) {
            let tall = room.clamped(least, height)
            if !found.contains(tall) { found.append(tall) }
        }
        for gap in [metrics.gap, 0] {
            let from = around.screen.minY + gap, to = around.screen.maxY - gap
            switch side {
            case .right, .left:
                let across = metrics.body(side, tip: tip, along: 0, height: 1)
                var top = from, bottom = to
                for block in around.blocks where block.maxX + gap > across.minX && block.minX - gap < across.maxX {
                    if block.minY >= tip.y {
                        bottom = min(bottom, block.minY - gap)
                    } else if block.maxY <= tip.y {
                        top = max(top, block.maxY + gap)
                    } else {
                        top = bottom
                    }
                }
                add(bottom - top)
                if let area {
                    add(area.minY - top)
                    add(bottom - area.maxY)
                    add(metrics.roomy)
                }
            case .under:
                let edge = tip.y + metrics.arrow
                add(to - edge)
                if let area {
                    add(area.minY - edge)
                    add(metrics.roomy)
                }
                for block in around.blocks where block.minY - gap > edge { add(block.minY - gap - edge) }
            case .over:
                let edge = tip.y - metrics.arrow
                add(edge - from)
                if let area {
                    add(edge - area.maxY)
                    add(metrics.roomy)
                }
                for block in around.blocks where block.maxY + gap < edge { add(edge - block.maxY - gap) }
            }
        }
        return found
    }

    /// The places along the arrow's edge to try: `first`, the middle, the ends of the arrow's travel, and
    /// each place an edge of the body meets something.
    private func places(on side: Side, tip: CGPoint, height: CGFloat, first: CGFloat) -> [CGFloat] {
        let length = side.isBeside ? height : metrics.width, start = side.isBeside ? tip.y : tip.x, gap = metrics.gap
        let least = metrics.nearest, most = length - metrics.nearest
        guard most >= least else { return [length / 2] }
        var found: [CGFloat] = []
        func add(_ along: CGFloat) {
            let place = along.clamped(least, most)
            if !found.contains(place) { found.append(place) }
        }
        for place in [first, length / 2, least, most, metrics.round, length - metrics.round] { add(place) }
        func meet(_ rect: CGRect, gaps: [CGFloat]) {
            for gap in gaps {
                for line in side.isBeside ? [rect.minY + gap, rect.maxY - gap] : [rect.minX + gap, rect.maxX - gap] {
                    add(start - line)
                    add(start - line + length)
                }
            }
        }
        meet(around.screen, gaps: [0, gap])
        for block in around.blocks { meet(block, gaps: [0, -gap]) }
        if let area = around.area { meet(area, gaps: [0]) }
        for pin in around.otherPins { meet(pin, gaps: [0]) }
        return found
    }

    // MARK: What a place costs

    /// How much of `body` is off the screen or over a block, in square points.
    private func covering(_ body: CGRect) -> CGFloat {
        body.area - body.overlap(around.screen) + around.blocks.reduce(0) { $0 + body.overlap($1) }
    }

    /// `covering`, with everything the gap nearer.
    private func crowding(_ body: CGRect) -> CGFloat {
        body.area - body.overlap(innerScreen) + paddedBlocks.reduce(0) { $0 + body.overlap($1) }
    }

    /// The best place on `side` for a comment that opens. Nil when every place there covers more than the
    /// best one found so far, which costs `found`.
    private func opening(on side: Side, off: CGFloat, _ wanted: PinPopoverPlace.Wanted, under found: Cost?) -> Opening? {
        guard let tip = arrowTip(side, off: off) else { return nil }
        var candidates: [(height: CGFloat, along: CGFloat, body: CGRect, covering: CGFloat)] = []
        for now in heights(on: side, tip: tip, wanted: wanted.height, clearing: around.area) {
            for along in places(on: side, tip: tip, height: now, first: (side.isBeside ? now : metrics.width) / 2) {
                let body = metrics.body(side, tip: tip, along: along, height: now)
                candidates.append((now, along, body, covering(body)))
            }
        }
        let least = candidates.lazy.map(\.covering).min() ?? 0
        if let found, least > found[0] + Self.near { return nil }
        let readable = readable(wanted), readableGrown = min(wanted.grown, metrics.roomy)
        // With the field full, the best this side has.
        let grownHeights = heights(on: side, tip: tip, wanted: wanted.grown, clearing: nil)
        var full: Cost?
        for tall in grownHeights {
            for along in places(on: side, tip: tip, height: tall, first: tall / 2) {
                var cost = Cost()
                cost[0] = covering(metrics.body(side, tip: tip, along: along, height: tall))
                cost[1] = max(0, readableGrown - tall)
                cost[2] = wanted.grown - tall
                if full.map({ cost.isLess(than: $0) }) ?? true { full = cost }
            }
        }
        guard let full else { return nil }
        let wholeRooms = heights(on: side, tip: tip, wanted: wanted.height, clearing: nil)
        let order = Double(Side.allCases.firstIndex(of: side) ?? 0)
        var best: Opening?
        for (now, along, body, covering) in candidates where covering <= least + Self.near {
            let length = side.isBeside ? now : metrics.width, cut = wanted.height - now, scrolls = cut > Self.near, gap = crowding(body)
            var cost = Cost()
            cost[0] = covering
            cost[1] = max(0, readable - now)
            cost[2] = full[0]
            cost[3] = full[1]
            cost[4] = max(0, min(wanted.height, metrics.roomy) - now)
            cost[5] = areaCovered(by: body)
            cost[6] = scrolls ? 1 : 0
            cost[7] = gap
            cost[8] = cut
            cost[9] = movesAsItGrows(side, tip: tip, along: along, gap: gap, to: grownHeights, readable: readableGrown) ? 1 : 0
            cost[10] = full[2]
            cost[11] = Double(around.otherPins.count { body.overlap($0) > 0 })
            cost[12] = tightensCorner(along: along, length: length) ? 1 : 0
            cost[13] = order
            cost[14] = abs(along - length / 2)
            if let best, !cost.isLess(than: best.cost) { continue }
            let fillsItsRoom = gap < Self.near && wholeRooms.contains { abs($0 - now) < Self.near }
            best = Opening(place: PinPopoverPlace(side: side, tip: tip, along: along, height: now, home: along, opensClose: gap > Self.near,
                                                  cap: !scrolls || fillsItsRoom ? .infinity : now), cost: cost)
        }
        return best
    }

    /// The tenths of the area that `body` covers, rounded up.
    private func areaCovered(by body: CGRect) -> Double {
        guard let area = around.area, area.area > 0 else { return 0 }
        return (body.overlap(area) / area.area * 10 - Self.near).rounded(.up)
    }

    /// Under and over the pin, whether a full field reaches something this place is clear of, and so moves it aside.
    private func movesAsItGrows(_ side: Side, tip: CGPoint, along: CGFloat, gap: CGFloat, to grown: [CGFloat], readable: CGFloat) -> Bool {
        guard !side.isBeside else { return false }
        return !grown.contains { tall in
            tall >= readable - Self.near && crowding(metrics.body(side, tip: tip, along: along, height: tall)) <= gap + Self.near
        }
    }

    /// The arrow is near enough to a corner to tighten it, and a place further from it exists.
    private func tightensCorner(along: CGFloat, length: CGFloat) -> Bool {
        let round = metrics.round
        return max(0, round - along) + max(0, round - (length - along)) > max(0, 2 * round - length) + Self.near
    }
}

private extension SIMD16<Double> {
    func isLess(than other: Self) -> Bool {
        for index in indices where abs(self[index] - other[index]) > PinPopoverRule.near { return self[index] < other[index] }
        return false
    }
}

private extension CGFloat {
    func clamped(_ least: CGFloat, _ most: CGFloat) -> CGFloat { Swift.min(Swift.max(self, least), most) }
}

private extension CGRect {
    var area: CGFloat { width * height }

    /// The area the two share. `intersection` gives a null rect, with infinite edges, when they share none.
    func overlap(_ other: CGRect) -> CGFloat {
        max(0, min(maxX, other.maxX) - max(minX, other.minX)) * max(0, min(maxY, other.maxY) - max(minY, other.minY))
    }
}
