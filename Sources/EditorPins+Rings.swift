import QuartzCore

extension EditorPins {
    /// A selected pin's ring over `rect` of the editor: white, or where that does not stand out from the picture there, its
    /// maker's dark one (`PinShading.ringDeepColor`), and live ink's deep blue on content too light for white and too dark for
    /// the person's blue.
    func ringTint(of drop: PinPlacement.Drop, over rect: CGRect, toImage: CGAffineTransform, markStyle: MarkStyle, was: PinGel.Tint?) -> PinGel.Tint {
        let own = PinShading.ringDeepColor(of: drop.maker, resolved: drop.resolved, markStyle: markStyle)
        let deeper = PinShading.deepColor(of: drop.maker, resolved: drop.resolved, markStyle: markStyle)
        return .ring(markStyle.pin.gelRingColor, dark: [own] + (deeper.map { [$0] } ?? []), over: rect.applying(toImage), backdrop: backdrop, was: was,
                     margin: markStyle.pin.gelDeepMargin)
    }

    /// Masks the areas' gel and handles by `rings`, in this layer's coordinates, over the light of `areaShapes`,
    /// or lifts the mask when no ring is over them, so they draw without one.
    func hideUnderRings(_ rings: CGPath?, of areaShapes: [PinGel.Shape]) {
        guard let rings, let reach = PinGel.reach(of: areaShapes), rings.boundingBoxOfPath.intersects(reach) else {
            areas.mask = nil
            return
        }
        underRings.frame = reach
        var toMask = CGAffineTransform(translationX: -reach.minX, y: -reach.minY)
        underRings.path = rings.copy(using: &toMask).map { CGPath(rect: CGRect(origin: .zero, size: reach.size), transform: nil).subtracting($0) }
        if areas.mask !== underRings { areas.mask = underRings }
    }
}
