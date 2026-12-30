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
}
