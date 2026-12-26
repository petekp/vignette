import CoreGraphics
import Foundation

/// When each of a sent comment's pins leaves, comes near the pin on the card and is all the way in, at full motion.
/// They go in in number order. A pin near the card waits and leaves later, so none has to slow down on its way. The
/// more there are, the closer they follow each other and the quicker each goes in, so few are on their way in at once.
struct SentPinsTimes: Equatable {
    /// How long one pin alone flies, and the longest of several.
    static let alone: Double = 0.6
    private static let among: Double = 0.42
    /// The shortest a near pin flies, as a share of the farthest one's time.
    private static let shortest: Double = 0.5
    /// The least of the melt's times a pin takes to go in.
    private static let quickest: Double = 0.45
    /// How long before the first pin lands the next may come near it.
    private static let early: Double = 0.02
    /// How far before it comes near a pin starts to slow down, in sides of a pin.
    private static let slowing: CGFloat = 1.5

    /// How a pin's last stretch runs once the pin on the card draws it in.
    struct Stretch: Equatable {
        /// The pin's flight, as if it flew all the way.
        var flies: Double
        /// When it starts to slow down, and the share of its flight behind it then.
        var slows: Double
        var share: CGFloat
        /// When it is near enough that the surfaces reach, when it is drawn in and when it is all the way in.
        var near: Double
        var drawn: Double
        var isIn: Double
        /// The share of the melt's distances it has room for, less than 1 only for a pin that starts close to the card.
        var room: CGFloat
    }

    let leaves: [Double]
    /// When each is all the way in.
    let lands: [Double]
    /// Of the pins after the first.
    let stretches: [Int: Stretch]
    /// The size the pins that melt in come down to on their way, as a share of a pin. It is less when there are many, so
    /// they have room beside each other.
    let size: CGFloat
    private static let smallest: CGFloat = 0.5

    /// How far the middles of the pin on the card and one that comes in are apart with a `gap` in sides of that one.
    private static func away(_ gap: CGFloat, size: CGFloat, side: CGFloat) -> CGFloat { side * ((1 + size) / 2 + gap * size) }

    /// How far the pin at `place` still has to go when the surfaces begin to reach.
    func near(_ place: Int, melt: SentPinsMelt, side: CGFloat) -> CGFloat { (stretches[place]?.room ?? 1) * Self.away(melt.near, size: size, side: side) }

    /// For ways of these `lengths`, in number order, to a pin `side` wide.
    init(_ lengths: [CGFloat], melt: SentPinsMelt, side: CGFloat) {
        let size = 1 - (1 - Self.smallest) * min(CGFloat(max(lengths.count - 3, 0)) / 8, 1)
        self.size = size
        guard lengths.count > 1 else {
            leaves = lengths.map { _ in 0 }
            lands = lengths.map { _ in Self.alone }
            stretches = [:]
            return
        }
        let joining = lengths.count - 1, apart = min(melt.apart, melt.spread / Double(max(joining - 1, 1)))
        let quick = max(apart / melt.apart, Self.quickest)
        let farthest = max(lengths.max() ?? 0, 1)
        func flies(_ length: CGFloat) -> Double { Self.among * max(Self.shortest, sqrt(Double(length / farthest))) }
        var leaves = [Self.among - flies(lengths[0])], lands = [Self.among], stretches: [Int: Stretch] = [:]
        for place in 1...joining {
            let near = Self.among - Self.early + Double(place - 1) * apart
            let length = lengths[place], reaches = Self.away(melt.near, size: size, side: side), held = Self.away(melt.held, size: size, side: side)
            let room = min(1, 0.45 * length / (reaches + Self.slowing * side)), takes = flies(length), comes = (melt.reaches + melt.holds) * quick
            let start = room * (reaches + Self.slowing * side), end = room * reaches
            var (before, after): (CGFloat, CGFloat) = (0, 1)
            for _ in 0..<24 {
                let middle = (before + after) / 2
                if Self.left(middle, of: length) > start { before = middle } else { after = middle }
            }
            let speed = Self.speed(before, of: length, in: takes) + room * (reaches - held) / CGFloat(comes)
            let slows = near - Double(2 * (start - end) / max(speed, 1)), drawn = near + comes
            stretches[place] = Stretch(flies: takes, slows: slows, share: before, near: near, drawn: drawn, isIn: drawn + melt.pulls * quick, room: room)
            leaves.append(slows - Double(before) * takes)
            lands.append(drawn + melt.pulls * quick)
        }
        let first = leaves.min() ?? 0
        self.leaves = leaves.map { $0 - first }
        self.lands = lands.map { $0 - first }
        self.stretches = stretches.mapValues { stretch in
            var stretch = stretch
            stretch.slows -= first
            stretch.near -= first
            stretch.drawn -= first
            stretch.isIn -= first
            return stretch
        }
    }

    // MARK: The way left

    /// What is left of a way `length` long after `share` of its flight.
    private static func left(_ share: CGFloat, of length: CGFloat) -> CGFloat { length * (1 - SentPinsPath.travelled(share, among: true)) }

    /// How fast a pin flies there, in pt a second, when the flight takes `takes`.
    private static func speed(_ share: CGFloat, of length: CGFloat, in takes: Double) -> CGFloat {
        let step: CGFloat = 0.002
        return (left(share - step, of: length) - left(share + step, of: length)) / (2 * step) / CGFloat(takes)
    }

    /// How far the pin at `place` still has to go at `time` on its way `length` long. It never grows.
    func left(_ place: Int, at time: Double, of length: CGFloat, melt: SentPinsMelt, side: CGFloat) -> CGFloat {
        guard let stretch = stretches[place] else {
            let share = CGFloat((time - leaves[place]) / (lands[place] - leaves[place]))
            return length * (1 - SentPinsPath.travelled(share, among: lands.count > 1))
        }
        guard time > leaves[place] else { return length }
        guard time < stretch.isIn else { return 0 }
        if time < stretch.slows { return Self.left(CGFloat((time - leaves[place]) / stretch.flies), of: length) }
        let near = near(place, melt: melt, side: side), drawn = stretch.room * Self.away(melt.held, size: size, side: side)
        let speed = (near - drawn) / CGFloat(stretch.drawn - stretch.near)
        if time < stretch.near {
            // From its place and speed in flight to those it is drawn in from.
            let start = Self.left(stretch.share, of: length), takes = CGFloat(stretch.near - stretch.slows), t = CGFloat(time - stretch.slows) / takes, u = 1 - t
            let from = Self.speed(stretch.share, of: length, in: stretch.flies)
            return u * u * (1 + 2 * t) * start - t * u * u * takes * from + t * t * (3 - 2 * t) * near + t * t * u * takes * speed
        }
        if time < stretch.drawn { return near - CGFloat(time - stretch.near) * speed }
        let since = CGFloat(time - stretch.drawn), takes = CGFloat(stretch.isIn - stretch.drawn), coasts = min(speed * takes, drawn)
        return max(drawn - coasts * since / takes - (drawn - coasts) * since * since / (takes * takes), 0)
    }
}
