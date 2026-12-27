import QuartzCore

/// The thinking light on a live pin's edge, held at one moment (`CommentPinLook.Light`): a thinking band laid whole,
/// whose strokes are then cut to where the light is.
@MainActor
final class LivePinLight {
    let root = CALayer()
    private var band: (layer: ThinkingBand, strokes: [CAShapeLayer], lap: CGPath, scale: CGFloat)?

    init() { root.anchorPoint = .zero }

    /// Shows `light` on `pin` at `size` of its size, or no light.
    func show(_ light: CommentPinLook.Light?, on pin: LivePin, size: CGFloat, style: PinStyle, scale: CGFloat) {
        show(light, on: pin.teardrop(style), size: size, style: style, scale: scale)
    }

    func show(_ light: CommentPinLook.Light?, on teardrop: @autoclosure () -> PinTeardrop, size: CGFloat, style: PinStyle, scale: CGFloat) {
        guard let light, light.brightness > 0, size > 0 else {
            root.opacity = 0
            return
        }
        let teardrop = teardrop()
        let band = lay(round: teardrop.body, look: ThinkingBand.Look(Settings.shared.data.ui, lineWidth: GelLook.outline), scale: scale)
        root.opacity = Float(light.brightness)
        let tip = teardrop.tip
        root.setAffineTransform(CGAffineTransform(translationX: tip.x, y: tip.y).scaledBy(x: size, y: size).translatedBy(x: -tip.x, y: -tip.y))
        let middle = light.start + light.length / 2
        for (index, stroke) in band.enumerated() {
            // The band's strokes are nested, the longest first (`ThinkingBand`).
            let share = 1 - CGFloat(index) / CGFloat(band.count)
            let half = light.length * (share + (1 - share) * light.evenness) / 2
            // A loop is laid twice, so a turn is half of the stroke.
            stroke.strokeStart = (middle - half) / 2
            stroke.strokeEnd = (middle + half) / 2
        }
    }

    private func lay(round lap: CGPath, look: ThinkingBand.Look, scale: CGFloat) -> [CAShapeLayer] {
        if let band, band.lap == lap, band.layer.look == look, band.scale == scale { return band.strokes }
        band?.layer.removeFromSuperlayer()
        let layer = ThinkingBand(along: lap, loops: true, look: look, scale: scale, still: true)
        // `root` carries the brightness.
        layer.opacity = 1
        root.addSublayer(layer)
        let strokes = (layer.sublayers ?? []).compactMap { $0 as? CAShapeLayer }
        band = (layer, strokes, lap, scale)
        return strokes
    }

    /// The thinking light on `teardrop`, `time` seconds into thinking, as live ink runs it, or holds it with `still`.
    static func thinking(at time: Double, on teardrop: PinTeardrop, style: PinStyle, still: Bool) -> CommentPinLook.Light {
        let look = ThinkingBand.Look(Settings.shared.data.ui, lineWidth: GelLook.outline)
        guard !still else { return CommentPinLook.Light(start: 0, length: 1, evenness: 1, brightness: look.brightness * ThinkingBand.still) }
        let lap = max(teardrop.body.length, 1)
        let turns = CGFloat(time / LiveMarksLayer.thinkingPeriod)
        return CommentPinLook.Light(start: turns.truncatingRemainder(dividingBy: 1), length: min(look.length / lap, ThinkingBand.mostOfLoop),
                                    brightness: look.brightness)
    }
}
