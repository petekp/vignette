import QuartzCore

extension EditorPins {
    /// How much light a raised marker gives off, against 1 at rest.
    private static let raisedGlow: CGFloat = 2.4

    /// With Reduce Motion a marker stays at its height, and only its light says that it is raised.
    private var rises: CGFloat { Settings.shared.motionScale > 0 ? 1 : 0 }

    func height(of drop: PinPlacement.Drop, in what: Shown) -> CGFloat {
        PinHeight.marker(what.markStyle.pin.elevation, resolved: drop.resolved, out: what.out, raised: raises.share(of: drop.id) * rises,
                         held: holds.share(of: drop.id) * rises)
    }

    func light(of drop: PinPlacement.Drop, in what: Shown) -> PinGel.Shape.Light {
        var light = light?.beneath ?? PinGel.Shape.Light()
        light.glow += (Self.raisedGlow - 1) * raises.share(of: drop.id)
        light.glow *= 1 - what.out
        light.out = what.out
        return light
    }

    /// Pin `id`'s teardrop as its hover card draws it, in the view's coordinates, with its glass: raised all the way.
    func raisedTeardrop(of id: Pin.ID) -> (shape: PinTeardrop, glass: PinGel.Shape)? {
        guard let shown, let tint = teardrop(of: id)?.tint, let drop = shown.placement.drops.first(where: { $0.id == id }) else { return nil }
        return Self.raised(drop, tip: drop.tip.applying(shown.transform), side: shown.placement.side * shown.transform.a, tint: tint,
                           style: shown.markStyle.pin)
    }

    /// `drop` raised all the way, with its tip at `tip` and `side` across at rest.
    static func raised(_ drop: PinPlacement.Drop, tip: CGPoint, side: CGFloat, tint: PinGel.Tint, style: PinStyle) -> (shape: PinTeardrop, glass: PinGel.Shape) {
        let height = PinHeight.marker(style.elevation, resolved: drop.resolved, raised: Settings.shared.motionScale > 0 ? 1 : 0)
        let teardrop = PinTeardrop(number: drop.number, agent: drop.agent, tip: tip, orientation: drop.orientation,
                                   side: side * PinHeight.size(at: height, elevation: style.elevation), style: style)
        var glass = PinGel.Shape.body(of: teardrop, tint: tint, height: height)
        glass.light.glow = raisedGlow
        return (teardrop, glass)
    }
}
