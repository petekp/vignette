import CoreGraphics
import Foundation

/// How the pins of a sent comment become one on their card. Each comes near, the two surfaces reach for each other, a
/// neck forms and widens, and the pin is drawn in. The pin on the card swells and settles. The distances are the gaps
/// between two pins, in sides of a pin.
struct SentPinsMelt: Equatable {
    /// The gap at which the surfaces begin to reach, the one at which they touch and the one at which it is drawn in.
    var near: CGFloat
    var touches: CGFloat
    var held: CGFloat
    /// How long the surfaces reach before they touch, how long the neck is held, and how long the pull takes.
    var reaches: Double
    var holds: Double
    var pulls: Double
    /// How wide the neck is when the pin is drawn in, as a share of the pin.
    var neck: CGFloat
    /// The longest a pin goes in after the one before it, and the last of many after the first.
    var apart: Double
    var spread: Double
    /// The most the pin on the card swells past the size it settles at, as a share of it.
    var swell: CGFloat
    /// The swell's spring: how fast it turns, in radians a second, and how soon it dies away, 1 with no swing back.
    var turns: Double
    var damping: Double

    /// A quick pull, a clear neck and one small swing back.
    static let springy = SentPinsMelt(near: 0.5, touches: 0.3, held: -0.05, reaches: 0.022, holds: 0.036, pulls: 0.06, neck: 0.62, apart: 0.14, spread: 0.26,
                                      swell: 0.1, turns: 36, damping: 0.45)

    // MARK: The neck

    /// How far along the neck is at a `gap`: 0 until the surfaces touch and 1 once the pin is drawn in.
    func joined(at gap: CGFloat) -> CGFloat { min(max((touches - gap) / (touches - held), 0), 1) }

    /// How far, in pt, the surfaces of a pin of `radius` and the one it is `gap` pt from reach for each other. The neck this
    /// makes widens evenly as the pin comes, up to the pin's own width.
    func reach(gap: CGFloat, radius: CGFloat, side: CGFloat) -> CGFloat {
        let share = gap / side, begins = min(max((near - share) / (near - touches), 0), 1)
        let width = radius * (neck * joined(at: share) + (1 - neck) * min(max((held - share) / 0.6, 0), 1))
        // Two circles this far apart, blended by this much, meet in a neck `width` pt either side of the line between them.
        let blended = 4 * max(hypot(radius + gap / 2, width) - radius, 0)
        // One that sinks in stays blended until the other covers it, so no crease shows.
        let sinks = min(max(((held + 0.05) * side - gap) / radius, 0), 1) * min(max((gap / radius + 2) / 0.8, 0), 1)
        return begins * begins * (3 - 2 * begins) * max(blended, 1.4 * radius * sinks)
    }

    // MARK: The swell

    /// How long after the last pin is in the pin on the card is still.
    var settles: Double { log(150) / (turns * damping) }

    private var swing: Double { turns * (1 - damping * damping).squareRoot() }

    /// The share of its new size the pin on the card has, `time` after a pin went in.
    func grown(_ time: Double) -> CGFloat {
        guard time > 0 else { return 0 }
        return CGFloat(1 - exp(-damping * turns * time) * (cos(swing * time) + damping * turns / swing * sin(swing * time)))
    }

    /// How far, in pt, a push of 1 pt a second has moved the pin on the card `time` after it.
    func pushed(_ time: Double) -> CGFloat {
        guard time > 0 else { return 0 }
        return CGFloat(exp(-damping * turns * time) * sin(swing * time) / swing)
    }

    /// The swell `time` after a pin went in, 1 at its height.
    func swollen(_ time: Double) -> CGFloat {
        guard time > 0 else { return 0 }
        func at(_ time: Double) -> Double { exp(-damping * turns * time) * sin(swing * time) * min(time / 0.03, 1) }
        return CGFloat(at(time) / at(max(atan(swing / (damping * turns)) / swing, 0.03)))
    }
}
