import CoreGraphics
import Foundation

/// When each of a sent comment's pins leaves, comes near the pin on the card and is all the way in, at full motion.
/// They go in in number order, at uneven beats: one from the far side of the pin on the card comes a little later, and the last
/// waits longest. The more there are, the closer they follow each other and the quicker each goes in.
struct SentPinsTimes: Equatable {
    /// The least of the melt's times a pin takes to go in.
    private static let quickest: Double = 0.45
    /// How much longer than the others the last pin waits.
    private static let beat: Double = 1.9
    /// How much longer the second waits when it comes in from where the first did, s.
    private static let waits: Double = 0.06
    /// The most of the melt's times a pin takes to go in when several do.
    private static let catches: Double = 0.85
    /// The least time a pin takes for its last way, s, so it never sinks in within a frame or two.
    private static let leastPull: Double = 0.045
    /// How long the last pin takes for it, s. That one slows as it goes in, and the swell takes over.
    private static let lastPulls: Double = 0.1
    /// How long before the first is in the next one's surface may begin to reach, s.
    private static let early: Double = 0.02
    /// How long after a pin is drawn in the pin on the card begins to swell, s.
    private static let swellsAfter: Double = 0.02
    /// How far before it comes near a pin starts to slow down, in sides of a pin.
    private static let slowing: CGFloat = 1.5

    /// How fast a pin is when the surfaces begin to reach and when it is drawn in, as shares of its even speed between them.
    private static let reaching: CGFloat = 2
    private static let sinking: CGFloat = 0.8

    /// How a pin's last stretch runs once the pin on the card draws it in.
    struct Stretch: Equatable {
        /// How it flies until it starts to slow down, when that is, and how far it still has to go then.
        var pace: SentPinsLeaving.Pace
        var slows: Double
        var from: CGFloat
        /// When it is near enough that the surfaces reach, when they touch, when it is drawn in and when it is all the way in.
        var near: Double
        var touches: Double
        var drawn: Double
        var isIn: Double
        /// The share of the melt's distances it has room for, less than 1 only for a pin that starts close to the card.
        var room: CGFloat
    }

    /// Where the first pin is as the landing's springs take it over.
    struct Caught: Equatable {
        var at: Double
        /// The share of its way it has left, and the shares it goes in a second.
        var left: CGFloat
        var speed: CGFloat

        /// Its middle from `end`, where `path` leads, and how fast that goes, in pt a second.
        func place(along path: SentPinsPath, from end: CGPoint) -> (from: CGVector, speed: CGVector) {
            let step: CGFloat = 1 / 960, at = path.point(1 - left), before = path.point(1 - left - speed * step)
            return (CGVector(dx: at.x - end.x, dy: at.y - end.y), CGVector(dx: (at.x - before.x) / step, dy: (at.y - before.y) / step))
        }
    }

    let leaves: [Double]
    /// How the first one flies.
    let pace: SentPinsLeaving.Pace
    /// When the first one's tip touches the card's corner, and each other is all the way in.
    let lands: [Double]
    /// Nil with no pins.
    let caught: Caught?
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

    /// For `paths` in number order, which come in from `sides`, to a pin `side` wide.
    init(_ paths: [SentPinsPath], sides: [CGFloat], leaving: SentPinsLeaving, melt: SentPinsMelt, landing: SentPinsLanding, side: CGFloat) {
        let size = 1 - (1 - Self.smallest) * min(CGFloat(max(paths.count - 3, 0)) / 8, 1)
        self.size = size
        guard let leader = paths.first else {
            (leaves, pace, lands, caught, stretches) = ([], .init(takes: SentPinsMotion.alone, power: leaving.speed), [], nil, [:])
            return
        }
        pace = leaving.first(along: leader)
        var taken = Self.taken(by: landing, at: pace)
        let touch = taken.at + Self.touches(taken, along: leader, by: landing, side: side)
        guard paths.count > 1 else {
            taken.at += SentPinsMotion.gathers
            (leaves, lands, caught, stretches) = ([SentPinsMotion.gathers], [SentPinsMotion.gathers + touch], taken, [:])
            return
        }
        let joining = paths.count - 1, apart = min(melt.apart, melt.spread / Double(max(joining - 1, 1)))
        let quick = min(max(apart / melt.apart, Self.quickest), Self.catches)
        // The beats between the pins that come in, as shares of an even one.
        let beats = (1...joining).map { place -> Double in
            guard place > 1 else { return 0 }
            return 0.6 + Double(abs(sides[place] - sides[place - 1])) / 2.4 + (place == joining && joining > 2 ? Self.beat - 1 : 0)
        }
        // One that comes in behind the first waits until that is there, and those after it make up for it.
        let waits = Self.waits * Double(max(1 - abs(sides[1] - sides[0]) / 0.8, 0))
        let even = joining > 1 ? (apart * Double(joining - 1) - waits) / beats.reduce(0, +) : 0
        let apartInTime = min(SentPinsMotion.follows, SentPinsMotion.lastFollows / Double(joining))
        let touching = Double(SentPinsPath.least(from: 0, to: 1) { Self.reached($0) >= (melt.near - melt.touches) / (melt.near - melt.held) })
        var leaves = [0.0], lands = [touch], stretches: [Int: Stretch] = [:], near = touch - Self.early + waits
        for place in 1...joining {
            near += even * beats[place - 1]
            let path = paths[place], length = path.length, reaches = Self.away(melt.near, size: size, side: side), held = Self.away(melt.held, size: size, side: side)
            let room = min(1, 0.45 * length / (reaches + Self.slowing * side)), comes = (melt.reaches + melt.holds) * quick
            let start = room * (reaches + Self.slowing * side), end = room * reaches
            let drawn = near + comes, left = length > 0 ? min(start / length, 1) : 0
            /// When it starts to slow down with a whole way that takes `takes`, and when it leaves for that.
            func flies(_ takes: Double) -> (pace: SentPinsLeaving.Pace, slows: Double, leaves: Double) {
                let pace = SentPinsLeaving.Pace(takes: takes, power: leaving.speed)
                let speed = length * pace.speed(left: left) + Self.reaching * room * (reaches - held) / CGFloat(comes)
                let slows = near - Double(2 * (start - end) / max(speed, 1))
                return (pace, slows, slows - pace.time(left: left))
            }
            // It leaves soon after the one before it, and takes as long as is left for its way.
            let follows = apartInTime * Double(place), air = SentPinsMotion.air
            let (pace, slows, leave) = flies(Double(SentPinsPath.least(from: air.lowerBound, to: air.upperBound) { flies(Double($0)).leaves <= follows }))
            let touches = near + comes * touching
            let isIn = drawn + (place == joining ? Self.lastPulls : max(melt.pulls * quick, Self.leastPull))
            stretches[place] = Stretch(pace: pace, slows: slows, from: start, near: near, touches: touches, drawn: drawn, isIn: isIn, room: room)
            leaves.append(leave)
            lands.append(isIn)
        }
        let first = (leaves.min() ?? 0) - SentPinsMotion.gathers
        self.leaves = leaves.map { $0 - first }
        self.lands = lands.map { $0 - first }
        taken.at -= first
        caught = taken
        self.stretches = stretches.mapValues { stretch in
            var stretch = stretch
            stretch.slows -= first
            stretch.near -= first
            stretch.touches -= first
            stretch.drawn -= first
            stretch.isIn -= first
            return stretch
        }
    }

    /// How long the pin at `place` gathers itself. One that has to wait begins early, so it is not still until it goes.
    func gathers(_ place: Int) -> Double { min(max(leaves[place], SentPinsMotion.gathers), SentPinsMotion.longestGather) }

    /// When the pin at `place` touches the card, or the pin on it.
    func touches(_ place: Int) -> Double { stretches[place]?.touches ?? lands[place] }

    /// The last moment the pin at `place` flies freely: its landing slows it from then on.
    func comesIn(_ place: Int) -> Double { stretches[place]?.near ?? caught?.at ?? lands[place] }

    /// When the pin on the card begins to swell with the one at `place`.
    func swells(_ place: Int) -> Double { stretches[place].map { $0.drawn + Self.swellsAfter } ?? lands[place] }

    // MARK: The way left

    /// The share of the way from where the surfaces begin to reach to where it is drawn in, after a share `t` of the time.
    private static func reached(_ t: CGFloat) -> CGFloat { 1 - between(1, reaching, 0, sinking, t, takes: 1) }

    /// Where the springs of `landing` take over a pin that flies at `pace`, counted from when it leaves: its speed grows against the way it
    /// has left until they would pull it as fast.
    private static func taken(by landing: SentPinsLanding, at pace: SentPinsLeaving.Pace) -> Caught {
        let share = min(max(1 - pace.power / (pace.takes * SentPinsLanding.takesOver * landing.pull), 0.1), 0.98), time = share * pace.takes
        let left = 1 - pace.travelled(time)
        return Caught(at: time, left: left, speed: pace.speed(left: left))
    }

    /// How long after that the pin's tip touches the card's corner.
    private static func touches(_ caught: Caught, along path: SentPinsPath, by landing: SentPinsLanding, side: CGFloat) -> Double {
        let speed = path.length * caught.speed, trail = SentPinsFlight.trail(at: speed, side: side)
        return landing.touches(from: path.length * caught.left, speed: -speed, trail: trail, longest: SentPinsFlight.furthestAhead(side: side))
    }

    /// When the first pin is still.
    func settled(along path: SentPinsPath, to end: CGPoint, by landing: SentPinsLanding, side: CGFloat) -> Double {
        guard let caught else { return 0 }
        let was = caught.place(along: path, from: end)
        return caught.at + landing.settles(from: was.from, speed: was.speed, trail: SentPinsFlight.trail(at: path.length * caught.speed, side: side))
    }

    /// Between two places with a speed at each, `t` of the time `takes` after the first.
    private static func between(_ start: CGFloat, _ from: CGFloat, _ end: CGFloat, _ to: CGFloat, _ t: CGFloat, takes: CGFloat) -> CGFloat {
        let u = 1 - t
        return u * u * (1 + 2 * t) * start - t * u * u * takes * from + t * t * (3 - 2 * t) * end + t * t * u * takes * to
    }

    /// How far the pin at `place` still has to go at `time` along `path`, less than 0 while the first is past its place.
    func left(_ place: Int, at time: Double, along path: SentPinsPath, melt: SentPinsMelt, landing: SentPinsLanding, side: CGFloat) -> CGFloat {
        let length = path.length
        guard let stretch = stretches[place] else {
            guard let caught else { return 0 }
            guard time < caught.at else { return landing.body(from: length * caught.left, speed: -length * caught.speed, after: time - caught.at) }
            return length * (1 - pace.travelled(time - leaves[place]))
        }
        guard time > leaves[place] else { return length }
        guard time < stretch.isIn else { return 0 }
        if time < stretch.slows { return length * (1 - stretch.pace.travelled(time - leaves[place])) }
        let near = near(place, melt: melt, side: side), drawn = stretch.room * Self.away(melt.held, size: size, side: side)
        let speed = (near - drawn) / CGFloat(stretch.drawn - stretch.near)
        if time < stretch.near {
            // From its place and speed in flight to those it is drawn in from.
            return Self.between(stretch.from, length * stretch.pace.speed(left: length > 0 ? min(stretch.from / length, 1) : 0), near,
                                Self.reaching * speed, CGFloat((time - stretch.slows) / (stretch.near - stretch.slows)), takes: CGFloat(stretch.near - stretch.slows))
        }
        if time < stretch.drawn { return near - (near - drawn) * Self.reached(CGFloat((time - stretch.near) / (stretch.drawn - stretch.near))) }
        let since = CGFloat(time - stretch.drawn), takes = CGFloat(stretch.isIn - stretch.drawn)
        if place == lands.count - 1 { return max(Self.between(drawn, Self.sinking * speed, 0, 0, since / takes, takes: takes), 0) }
        let coasts = min(Self.sinking * speed * takes, drawn)
        return max(drawn - coasts * since / takes - (drawn - coasts) * since * since / (takes * takes), 0)
    }
}
