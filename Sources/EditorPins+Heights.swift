import QuartzCore

extension EditorPins {
    typealias Raised = (shape: PinTeardrop, glass: PinGel.Shape)

    /// What the glass of a teardrop at `corner` in the view bends, for a layer whose coordinates start there, with the
    /// outlines under it.
    func behindTeardrop(at corner: CGPoint) -> PinGelBody.Behind? {
        guard let shown, let bent = behind.behind(CGAffineTransform(translationX: corner.x, y: corner.y).concatenating(shown.transform.inverted())) else { return nil }
        return (bent, outlines.map { $0.beneath.offsetBy(dx: -corner.x, dy: -corner.y) })
    }

    /// How much light a raised marker gives off, against 1 at rest.
    private static let raisedGlow: CGFloat = 2.4

    /// With Reduce Motion a marker stays at its height, and only its light says that it is raised.
    private var rises: CGFloat { Settings.shared.motionScale > 0 ? 1 : 0 }

    func height(of drop: PinPlacement.Drop, in what: Shown) -> CGFloat {
        PinHeight.marker(what.markStyle.pin.elevation, resolved: drop.resolved, out: what.out, raised: raises.share(of: drop.id) * rises,
                         held: holds.share(of: drop.id) * rises)
    }

    /// The box each teardrop and cluster fills at its largest, in image px.
    func bodies(of what: Shown) -> [CGRect] {
        let style = what.markStyle.pin, largest = PinHeight.size(at: PinHeight.marker(style.elevation, raised: 1, held: 1), elevation: style.elevation)
        return what.placement.drops.map {
            PinTeardrop(number: $0.number, agent: $0.agent, tip: $0.tip, orientation: $0.orientation, side: what.placement.side * largest, style: style).square
        } + what.placement.clusters.map(\.frame) + [what.offer?.whole].compactMap { $0 }
    }

    func light(of drop: PinPlacement.Drop, in what: Shown) -> PinGel.Shape.Light {
        var light = light?.beneath ?? PinGel.Shape.Light()
        light.glow += (Self.raisedGlow - 1) * raises.share(of: drop.id)
        light.glow *= 1 - what.out
        light.out = what.out
        return light
    }

    /// Pin `id`'s teardrop as its hover card draws it, in the view's coordinates, with its glass: raised all the way.
    func raisedTeardrop(of id: Pin.ID) -> Raised? {
        guard let shown, let tint = teardrop(of: id)?.tint, let drop = shown.placement.drops.first(where: { $0.id == id }) else { return nil }
        return Self.raised(drop, tip: drop.tip.applying(shown.transform), side: shown.placement.side * shown.transform.a, tint: tint,
                           style: shown.markStyle.pin)
    }

    /// `drop` raised all the way, with its tip at `tip` and `side` across at rest.
    static func raised(_ drop: PinPlacement.Drop, tip: CGPoint, side: CGFloat, tint: PinGel.Tint, style: PinStyle) -> Raised {
        let height = PinHeight.marker(style.elevation, resolved: drop.resolved, raised: Settings.shared.motionScale > 0 ? 1 : 0)
        let teardrop = PinTeardrop(number: drop.number, agent: drop.agent, tip: tip, orientation: drop.orientation,
                                   side: side * PinHeight.size(at: height, elevation: style.elevation), style: style)
        var glass = PinGel.Shape.body(of: teardrop, tint: tint, height: height)
        glass.light.glow = raisedGlow
        return (teardrop, glass)
    }
}
