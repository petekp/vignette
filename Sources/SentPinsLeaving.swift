import CoreGraphics
import Foundation

/// How a sent comment's pins leave, and which of them go round their card before they land.
struct SentPinsLeaving: Equatable {
    /// How a pin that goes round its card does.
    enum Circle: Int {
        /// Behind the card's corner, out past its edge, and back to the corner.
        case corner
        /// Behind the whole card and back along its edge.
        case card
        /// Round the corner twice.
        case twice
    }

    /// How many times its even speed a pin leaves at. It slows down all the way from there.
    var speed: Double
    /// The furthest from the card a pin may start and still go round it, in pt, and the share of those that do.
    var circlesWithin: Double
    var circles: Double
    var circle: Circle

    init(_ ui: UITweaks) {
        (speed, circlesWithin, circles) = (ui.sentPinSpeed, ui.sentPinCirclesWithin, ui.sentPinCircles)
        circle = Circle(rawValue: Int(ui.sentPinCircle)) ?? .corner
    }

    static let standard = SentPinsLeaving(UITweaks())

    /// The same with every pin going straight to its card.
    var straight: SentPinsLeaving {
        var leaving = self
        leaving.circles = 0
        return leaving
    }

    /// Whether a pin left at `start` goes round `card`. The place alone decides, so a send taken back goes back the same way.
    func goesRound(from start: CGPoint, card: CGRect, side: CGFloat) -> Bool {
        let away = hypot(max(card.minX - start.x, start.x - card.maxX, 0), max(card.minY - start.y, start.y - card.maxY, 0))
        guard away > side, away <= circlesWithin else { return false }
        let mixed = sin(start.x.rounded() * 12.9898 + start.y.rounded() * 78.233) * 43758.5453
        return Double(mixed - mixed.rounded(.down)) < circles
    }

    /// How a pin flies: fastest as it leaves, and slower all the way.
    struct Pace: Equatable {
        /// How long the whole way would take, s.
        let takes: Double
        /// How many times its even speed it leaves at.
        let power: Double

        /// The share of its way behind a pin `time` after it left.
        func travelled(_ time: Double) -> CGFloat { CGFloat(1 - pow(1 - min(max(time / takes, 0), 1), power)) }
        /// The shares of its way it goes in a second with the share `left` before it.
        func speed(left: CGFloat) -> CGFloat { CGFloat(power / takes * pow(Double(left), 1 - 1 / power)) }
        /// How long after it left it has the share `left` before it.
        func time(left: CGFloat) -> Double { takes * (1 - pow(Double(left), 1 / power)) }
    }

    /// How the first pin flies along `path`.
    func first(along path: SentPinsPath) -> Pace {
        guard path.front > 0 else { return Pace(takes: SentPinsMotion.alone, power: speed) }
        // A longer way takes longer, at a more even speed, so it never looks like waiting.
        let round = Double(max(path.length - path.reach, 0)) / Self.roundIn
        return Pace(takes: min(SentPinsMotion.alone + round, Self.longest), power: 1 + (speed - 1) / 2)
    }

    /// How many more pt of its way take a second longer, and the longest a whole way takes, s.
    private static let roundIn: Double = 1000
    private static let longest: Double = 1.05
}
