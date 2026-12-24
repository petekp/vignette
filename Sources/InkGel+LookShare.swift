import QuartzCore

extension InkGel {
    /// Steps `fade` toward the colour `deepness`, evenly through the looks between, and gives the colour it
    /// shows. A first colour shows at once.
    static func fade(_ fade: inout InkColourFade?, toward deepness: CGFloat, at now: CFTimeInterval, sheathDepth: Double) -> CGFloat {
        let toward = lookShare(of: deepness, sheathDepth: sheathDepth)
        var stepped = fade ?? InkColourFade(at: toward, now: now)
        let shown = stepped.step(to: now, toward: toward, settling: Settings.shared.motionUI.inkGelColourFade)
        fade = stepped
        return self.deepness(atLookShare: shown, sheathDepth: sheathDepth)
    }

    /// A line's colour, 0 the ice and 1 the deep blue, as the share of the way between them its look has
    /// gone, so a fade that moves evenly in the share changes the look evenly. The deep sheath
    /// (`sheathOver` in InkGelLight.h) shows at the line's edge from `0.12 / sheathDepth` and covers its
    /// middle from `1.28 / sheathDepth`, and outside those only the glow changes.
    static func lookShare(of deepness: CGFloat, sheathDepth: Double) -> CGFloat {
        let knots = lookKnots(sheathDepth: sheathDepth)
        return along(knots.map { ($0.deepness, $0.share) }, at: deepness)
    }

    /// The colour whose look is `share` of the way from the ice to the deep blue (`lookShare`).
    static func deepness(atLookShare share: CGFloat, sheathDepth: Double) -> CGFloat {
        let knots = lookKnots(sheathDepth: sheathDepth)
        return along(knots.map { ($0.share, $0.deepness) }, at: share)
    }

    /// The share of a fade the sheath's growth takes; the glow's change outside it takes the rest.
    private static let sheathShare: CGFloat = 0.8

    private static func lookKnots(sheathDepth: Double) -> [(deepness: CGFloat, share: CGFloat)] {
        let depth = CGFloat(max(sheathDepth, 0.01))
        let starts = min(0.12 / depth, 1), covers = min(1.28 / depth, 1)
        let glow = 1 - sheathShare
        let below = glow * starts, sheath = covers > starts ? sheathShare + glow * (covers - starts) : 0, above = glow * (1 - covers)
        let whole = below + sheath + above
        return [(0, 0), (starts, below / whole), (covers, (below + sheath) / whole), (1, 1)]
    }

    /// The piecewise-linear curve through `knots`, rising in both, at `x`.
    private static func along(_ knots: [(x: CGFloat, y: CGFloat)], at x: CGFloat) -> CGFloat {
        let x = min(max(x, 0), 1)
        for (low, high) in zip(knots, knots.dropFirst()) where x <= high.x && high.x > low.x {
            return low.y + (high.y - low.y) * (x - low.x) / (high.x - low.x)
        }
        return knots.last?.y ?? x
    }
}
