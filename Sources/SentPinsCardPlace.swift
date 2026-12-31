import AppKit

/// Where the pins land: the card's corner as the screen draws it, so a card that moves carries them with it. While the card is
/// not drawn it is the card's place at rest.
struct SentPinsCardPlace {
    private(set) var place: CGPoint
    /// The card's corner as last read.
    private(set) var card: CGPoint
    /// How far `place` is from the card, springing to nothing. It takes up the jump as the card is first drawn.
    private var apart = SentPinsFollower(.zero)
    private(set) var isDrawn = false
    /// The card has not come to its place yet: it slides in, and until it is there the pins fly to that place, not after the card.
    private var arrives = true
    private var wasAway: CGFloat = .infinity
    /// How near its place, in pt, a card that slides in has arrived.
    private static let near: CGFloat = 8
    /// Where the card was over the last `lags`, and how long ago.
    private var past: [(place: CGPoint, ago: Double)] = []
    /// How long the card has been all but still, s.
    private var rested: Double = 0
    /// Its place at rest moved since the last refresh.
    private(set) var restMoves = false
    private var rest: CGPoint
    /// How far the flight's panel may be behind the card on the display: 2 refreshes of 60 a second.
    private static let lags: Double = 2.0 / 60
    /// Longer than the card's springs take to turn round, so one swing's end is not rest. Each swing is slower than the last.
    private static let rests: Double = 0.06
    /// How far the card may go in `lags`, in points, before two copies of the pins show side by side.
    private static let sways: CGFloat = 1

    init(_ place: CGPoint) { (self.place, card, rest) = (place, place, place) }

    mutating func move(with drawn: CGPoint?, rest: CGPoint, for time: Double) {
        restMoves = hypot(rest.x - self.rest.x, rest.y - self.rest.y) > 0.25
        self.rest = rest
        past = past.map { ($0.place, $0.ago + time) }.filter { $0.ago <= Self.lags + 0.001 } + [(card, time)]
        card = drawn ?? rest
        rested = lag > Self.sways ? 0 : rested + time
        let away = hypot(card.x - rest.x, card.y - rest.y)
        if arrives { place = rest }
        if arrives || !isDrawn || drawn == nil { apart = SentPinsFollower(CGPoint(x: place.x - card.x, y: place.y - card.y)) }
        // One that comes to its place fast is past it in the next refresh.
        if drawn != nil, away < Self.near || away > wasAway { arrives = false }
        wasAway = drawn == nil ? .infinity : away
        isDrawn = drawn != nil
        guard !arrives else { return }
        apart.follow(.zero, for: time)
        place = CGPoint(x: card.x + apart.place.x, y: card.y + apart.place.y)
    }

    /// The furthest the card is from where the display may still show the flight's panel.
    var lag: CGFloat { past.map { hypot($0.place.x - card.x, $0.place.y - card.y) }.max() ?? 0 }
    var isStill: Bool { rested >= Self.rests }
    var isOnCard: Bool { isDrawn && !arrives && hypot(apart.place.x, apart.place.y) <= SentPinsLanding.still }
}

/// A point that follows another that may move or jump, as a spring with no bounce does.
struct SentPinsFollower {
    var place: CGPoint
    private var speed = CGVector.zero
    private static let stiffness: CGFloat = 30

    init(_ place: CGPoint) { self.place = place }

    mutating func follow(_ target: CGPoint, for time: Double) {
        let w = Self.stiffness, t = CGFloat(time), decay = exp(-w * t)
        func step(_ x: CGFloat, _ v: CGFloat) -> (CGFloat, CGFloat) { ((x + (v + w * x) * t) * decay, (v - w * (v + w * x) * t) * decay) }
        let (x, dx) = step(place.x - target.x, speed.dx), (y, dy) = step(place.y - target.y, speed.dy)
        place = CGPoint(x: target.x + x, y: target.y + y)
        speed = CGVector(dx: dx, dy: dy)
    }
}
