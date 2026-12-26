import AppKit
import QuartzCore

/// One comment's pin in a given look (`CommentPinLook`), in the gel and the thinking light live comments wear: its
/// area's outline, its teardrop, its number or check, and the light on its edge, from the bottom up. It
/// draws what it is told and animates nothing itself.
@MainActor
final class CommentPinLayer {
    let root = CALayer()
    /// The view whose window the gel is lit in.
    weak var host: NSView? {
        didSet {
            outlineGel.host = host
            teardropGel.host = host
        }
    }

    /// What does not change from one moment of a finish to the next.
    private struct Laid {
        let pin: LivePin
        let markStyle: MarkStyle
        let bandLook: ThinkingBand.Look
        let teardrop: PinTeardrop
        let body: PinGel.Shape
        let tint: PinGel.Tint
        let resolvedTint: PinGel.Tint

        var style: PinStyle { markStyle.pin }
    }

    private var laid: Laid?
    private var backdrop: LivePacket.Luminance?
    private let outline = CALayer()
    private let outlineGel = PinGel(scale: 2, name: "comment outline", bordered: true, inPieces: true)
    private let teardropGel = PinGel(scale: 2, name: "comment teardrop", bordered: true, inPieces: true)
    private let number = PinLayer(scale: 2, body: false)
    private let checkFace = CALayer()
    private let check = CAShapeLayer()
    private let lights = CALayer()
    private var edgeBand: Band?
    /// From the tip to the area's far corner, one each way round.
    private var arms: [Band] = []
    private let uncovered = CALayer()
    private var scale: CGFloat = 2

    /// A thinking band laid whole, whose strokes are then cut to where the light is.
    private struct Band {
        let layer: ThinkingBand
        let strokes: [CAShapeLayer]
        let path: CGPath

        init(along path: CGPath, loops: Bool, look: ThinkingBand.Look, scale: CGFloat) {
            layer = ThinkingBand(along: path, loops: loops, look: look, scale: scale, still: true)
            strokes = (layer.sublayers ?? []).compactMap { $0 as? CAShapeLayer }
            self.path = path
        }
    }

    init() {
        for layer in [root, outline, checkFace, check, lights, uncovered] { layer.anchorPoint = .zero }
        outline.addSublayer(outlineGel)
        check.fillColor = nil
        check.lineCap = .round
        check.lineJoin = .round
        checkFace.shadowColor = CGColor(gray: 0, alpha: 1)
        checkFace.shadowOffset = .zero
        checkFace.addSublayer(check)
        root.sublayers = [outline, teardropGel, number.root, checkFace, lights]
    }

    func setScale(_ scale: CGFloat) {
        guard scale != self.scale else { return }
        self.scale = scale
        outlineGel.setScale(scale)
        teardropGel.setScale(scale)
        number.setScale(scale)
        check.contentsScale = scale
        dropBands()
    }

    /// Shows `pin` in `look`, over a page as bright as `backdrop`, which decides its edge.
    func show(_ pin: LivePin, in look: CommentPinLook, over backdrop: LivePacket.Luminance?, markStyle: MarkStyle, bandLook: ThinkingBand.Look) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let laid = lay(pin, over: backdrop, markStyle: markStyle, bandLook: bandLook)
        let size = max(look.size, 0), isIn = size < 0.01
        let tint = laid.tint.toward(laid.resolvedTint, by: look.resolved)
        root.opacity = Float(look.opacity)
        outlineGel.show(outlines(of: laid, in: look, tint: tint), drifting: false, moving: false)
        uncover(look.pulse, along: laid)
        teardropGel.show(isIn ? [] : [Self.grown(laid.body, to: size, tip: pin.tip, tint: tint)], drifting: false, moving: false)
        number.growth = max(size, 0.01)
        number.root.opacity = isIn ? 0 : Float(look.numberOpacity)
        checkFace.opacity = isIn ? 0 : Float(look.checkOpacity)
        checkFace.setAffineTransform(Self.scaling(by: size, about: pin.tip))
        check.strokeEnd = look.checkDrawn
        light(isIn ? nil : look.light, size: size, on: laid)
        light(look.pulse, on: laid)
        CATransaction.commit()
    }

    /// The thinking light on `pin`, `time` seconds into thinking, as live ink runs it, or holds it with `still`.
    static func thinkingLight(at time: Double, on pin: LivePin, style: PinStyle, bandLook: ThinkingBand.Look, still: Bool) -> CommentPinLook.Light {
        guard !still else { return CommentPinLook.Light(start: 0, length: 1, evenness: 1, brightness: bandLook.brightness * stillBrightness) }
        let lap = max(pin.teardrop(style).body.length, 1)
        let turns = CGFloat(time / LiveMarksLayer.thinkingPeriod)
        return CommentPinLook.Light(start: turns.truncatingRemainder(dividingBy: 1), length: min(bandLook.length / lap, longestBand),
                                    brightness: bandLook.brightness)
    }

    /// The most of its loop a thinking band takes up (`ThinkingBand`).
    private static let longestBand: CGFloat = 0.5
    /// The share of its brightness a thinking band holds at with Reduce Motion (`ThinkingBand`).
    private static let stillBrightness: CGFloat = 0.35

    // MARK: Laying it out

    private func lay(_ pin: LivePin, over backdrop: LivePacket.Luminance?, markStyle: MarkStyle, bandLook: ThinkingBand.Look) -> Laid {
        let samePage = backdrop?.cells == self.backdrop?.cells
        if let laid, laid.pin == pin, laid.markStyle == markStyle, laid.bandLook == bandLook, samePage { return laid }
        self.backdrop = backdrop
        let style = markStyle.pin, teardrop = pin.teardrop(style)
        let strips = pin.area.map { PinGel.Tint.strips(along: $0, width: style.gelRod) } ?? []
        func tint(resolved: Bool) -> PinGel.Tint {
            .pin(.person, resolved: resolved, over: teardrop.square, along: strips, backdrop: backdrop, markStyle: markStyle)
        }
        let next = Laid(pin: pin, markStyle: markStyle, bandLook: bandLook, teardrop: teardrop,
                        body: .body(of: teardrop, dome: teardrop.square.height / 2 * style.gelDome, tint: tint(resolved: false)),
                        tint: tint(resolved: false).withOwnDeep(share: style.gelDeep), resolvedTint: tint(resolved: true).withOwnDeep(share: style.gelDeep))
        laid = next
        number.show(teardrop, maker: .person, pointScale: 1, markStyle: markStyle)
        layCheck(in: teardrop.square, markStyle: markStyle)
        dropBands()
        return next
    }

    private func layCheck(in square: CGRect, markStyle: MarkStyle) {
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: square.minX + square.width * x, y: square.minY + square.height * y) }
        let path = CGMutablePath()
        path.addLines(between: [point(0.3, 0.52), point(0.44, 0.66), point(0.7, 0.37)])
        check.path = path
        check.lineWidth = square.width * 0.1
        check.strokeColor = markStyle.wordColor.cgColor
        checkFace.shadowOpacity = Float(min(max(markStyle.pin.gelFaceShadow, 0), 1))
        checkFace.shadowRadius = markStyle.pin.gelFaceShadowRadius
    }

    private func dropBands() {
        edgeBand?.layer.removeFromSuperlayer()
        edgeBand = nil
        arms.forEach { $0.layer.removeFromSuperlayer() }
        arms = []
        outline.mask = nil
    }

    // MARK: Gel

    private func outlines(of laid: Laid, in look: CommentPinLook, tint: PinGel.Tint) -> [PinGel.Shape] {
        let rod = laid.style.gelRod
        guard let area = laid.pin.area else { return look.pulse.map { ring($0, round: laid, tint: tint) } ?? [] }
        guard let pulse = look.pulse else {
            return look.outline < 0.01 ? [] : [.outline(area, width: rod * look.outline, tint: tint)]
        }
        return pulse.travel < 1 ? [.outline(area, width: rod, tint: tint)] : []
    }

    /// The ring of gel a pulse from a point is: it widens round the tip and thins to nothing.
    private func ring(_ pulse: CommentPinLook.Pulse, round laid: Laid, tint: PinGel.Tint) -> [PinGel.Shape] {
        let width = laid.style.gelRod * (1 - pulse.travel) * pulse.brightness
        let radius = laid.style.side * Self.ringReach * pulse.travel
        guard width > 0.2, radius > width else { return [] }
        let tip = laid.pin.tip
        return [PinGel.Shape(rect: CGRect(x: tip.x - radius, y: tip.y - radius, width: radius * 2, height: radius * 2), radius: radius, sharp: nil,
                             rod: width, tint: tint, bordered: false)]
    }

    /// How far a ring goes, in pin sizes.
    private static let ringReach: CGFloat = 1.5

    private static func grown(_ body: PinGel.Shape, to size: CGFloat, tip: CGPoint, tint: PinGel.Tint) -> PinGel.Shape {
        var grown = body
        grown.rect = body.rect.applying(scaling(by: size, about: tip))
        grown.radius = body.radius * size
        grown.dome = body.dome * size
        grown.tint = tint
        return grown
    }

    private static func scaling(by size: CGFloat, about tip: CGPoint) -> CGAffineTransform {
        CGAffineTransform(translationX: tip.x, y: tip.y).scaledBy(x: size, y: size).translatedBy(x: -tip.x, y: -tip.y)
    }

    // MARK: Light

    private func light(_ light: CommentPinLook.Light?, size: CGFloat, on laid: Laid) {
        guard let light, light.brightness > 0 else {
            edgeBand?.layer.opacity = 0
            return
        }
        let band = edgeBand ?? Band(along: laid.teardrop.body, loops: true, look: laid.bandLook, scale: scale)
        if edgeBand == nil {
            lights.addSublayer(band.layer)
            edgeBand = band
        }
        band.layer.opacity = Float(light.brightness)
        band.layer.setAffineTransform(Self.scaling(by: size, about: laid.pin.tip))
        let middle = light.start + light.length / 2
        for (index, stroke) in band.strokes.enumerated() {
            let share = Self.share(ofStroke: index, of: band)
            let half = light.length * (share + (1 - share) * light.evenness) / 2
            // A loop is laid twice, so a turn is half of the stroke.
            stroke.strokeStart = (middle - half) / 2
            stroke.strokeEnd = (middle + half) / 2
        }
    }

    private func light(_ pulse: CommentPinLook.Pulse?, on laid: Laid) {
        guard let pulse, pulse.brightness > 0, laid.pin.area != nil else {
            arms.forEach { $0.layer.opacity = 0 }
            return
        }
        layArms(of: laid)
        for arm in arms {
            arm.layer.opacity = Float(pulse.brightness)
            let length = min(laid.bandLook.length / max(arm.path.length, 1), Self.longestBand)
            for (index, stroke) in arm.strokes.enumerated() {
                let half = length * Self.share(ofStroke: index, of: arm) / 2
                stroke.strokeStart = max(pulse.travel - half, 0)
                stroke.strokeEnd = min(pulse.travel + half, 1)
            }
        }
    }

    /// Hides the outline behind a pulse that has run along it.
    private func uncover(_ pulse: CommentPinLook.Pulse?, along laid: Laid) {
        guard let pulse, laid.pin.area != nil else {
            if outline.mask != nil { outline.mask = nil }
            return
        }
        layArms(of: laid)
        for case let stroke as CAShapeLayer in uncovered.sublayers ?? [] { stroke.strokeStart = pulse.travel }
        if outline.mask !== uncovered { outline.mask = uncovered }
    }

    private func layArms(of laid: Laid) {
        guard arms.isEmpty, let area = laid.pin.area else { return }
        let tip = laid.pin.tip
        let far = CGPoint(x: area.minX + area.maxX - tip.x, y: area.minY + area.maxY - tip.y)
        arms = [CGPoint(x: far.x, y: tip.y), CGPoint(x: tip.x, y: far.y)].map { corner in
            let path = CGMutablePath()
            path.addLines(between: [tip, corner, far])
            return Band(along: path, loops: false, look: laid.bandLook, scale: scale)
        }
        arms.forEach { lights.addSublayer($0.layer) }
        uncovered.sublayers = arms.map { arm in
            let stroke = CAShapeLayer()
            stroke.path = arm.path
            stroke.fillColor = nil
            stroke.strokeColor = CGColor(gray: 0, alpha: 1)
            stroke.lineWidth = laid.style.gelRod + PinGel.lightMargin * 2
            // Square at the tip and the far corner, where the light of the two arms meets.
            stroke.lineCap = .square
            return stroke
        }
    }

    /// The length of a band's stroke as a share of its longest, which is laid first (`ThinkingBand`).
    private static func share(ofStroke index: Int, of band: Band) -> CGFloat {
        1 - CGFloat(index) / CGFloat(max(band.strokes.count, 1))
    }
}

private extension PinGel.Tint {
    /// The same tint with its deep edge's colour named, so it can be blended with another's.
    func withOwnDeep(share: CGFloat) -> PinGel.Tint {
        var tint = self
        tint.deep = deep ?? SRGB(red: color.red * share, green: color.green * share, blue: color.blue * share)
        return tint
    }

    func toward(_ other: PinGel.Tint, by share: CGFloat) -> PinGel.Tint {
        func blend(_ a: CGFloat, _ b: CGFloat) -> CGFloat { a + (b - a) * share }
        func blend(_ a: SRGB, _ b: SRGB) -> SRGB { SRGB(red: blend(a.red, b.red), green: blend(a.green, b.green), blue: blend(a.blue, b.blue)) }
        return PinGel.Tint(color: blend(color, other.color), deepness: blend(deepness, other.deepness), deep: blend(deep ?? color, other.deep ?? other.color))
    }
}
