import QuartzCore

extension EditorPins {
    /// A selected pin's ring over `rect` of the editor: its deep colour (`PinShading.ringDeepColor`) where that
    /// stands out more from the picture there, and its own, white, elsewhere, so it stands apart from every
    /// pin's colour on both.
    func ringTint(of drop: PinPlacement.Drop, over rect: CGRect, toImage: CGAffineTransform, markStyle: MarkStyle,
                          wasDeep: Bool?) -> PinGel.Tint {
        let style = markStyle.pin
        let deep = PinShading.ringDeepColor(of: drop.maker, resolved: drop.resolved, markStyle: markStyle)
        let deepness = PinGel.Tint.deepness(of: style.gelRingColor, deep: deep, over: rect.applying(toImage), backdrop: backdrop,
                                            wasDeep: wasDeep, margin: style.gelDeepMargin)
        return PinGel.Tint(color: style.gelRingColor, deepness: deepness, deep: deep)
    }
}
