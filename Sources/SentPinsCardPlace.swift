import AppKit

/// Where the pins land: the card's corner as the screen draws it, so a card that moves carries them with it. While the card is
/// not drawn it is the card's place at rest.
struct SentPinsCardPlace {
    private(set) var place: CGPoint
    /// The card's corner as last read.
    private(set) var card: CGPoint
    /// How far `place` is from the card, springing to nothing. It takes up the jump as the card is first drawn.
    private var apart = SentPinsFollower(.zero)
    private var isDrawn = false

    init(_ place: CGPoint) { (self.place, card) = (place, place) }

    mutating func move(with drawn: CGPoint?, rest: CGPoint, for time: Double) {
        card = drawn ?? rest
        if !isDrawn || drawn == nil { apart.place = CGPoint(x: place.x - card.x, y: place.y - card.y) }
        isDrawn = drawn != nil
        apart.follow(.zero, for: time)
        place = CGPoint(x: card.x + apart.place.x, y: card.y + apart.place.y)
    }

    var isOnCard: Bool { isDrawn && hypot(apart.place.x, apart.place.y) <= SentPinsLanding.still }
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
