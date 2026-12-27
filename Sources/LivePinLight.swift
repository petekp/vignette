import AppKit
import QuartzCore

/// The thinking light inside a pin: a second drawing of the pin's gel, lit, over the first and under the number. It shows in a
/// soft sector that goes round the pin once a beat, and it fades toward the pin's middle, so the number stays as it is. Core
/// Animation turns the sector, so the light costs the main thread nothing. A finish shows it at one moment (`CommentPinLook.Light`).
@MainActor
final class LivePinLight {
    let root = CALayer()
    private let gel: PinGel
    private let sector = CAGradientLayer()
    /// The pin's gel, lit.
    private var shapes: [PinGel.Shape] = []
    /// What shows, or fades in. Nil while the light is out, or on its way out.
    private var light: CommentPinLook.Light?
    /// Whether Core Animation turns the sector.
    private var runs = false
    /// Whether the gel is drawn, as it is until the light has faded out.
    private var isDrawn = false
    private var sectorLook: SectorLook?

    /// What the sector's colours follow.
    private struct SectorLook: Equatable {
        var share: Double
        var evenness: CGFloat
    }

    var isOn: Bool { light != nil }

    init(scale: CGFloat, host: NSView?) {
        gel = PinGel(scale: scale, name: "pin light")
        gel.isLight = true
        gel.host = host
        root.anchorPoint = .zero
        root.opacity = 0
        root.addSublayer(gel)
        sector.type = .conic
        sector.startPoint = CGPoint(x: 0.5, y: 0.5)
        sector.endPoint = CGPoint(x: 0.5, y: 0)
        sector.locations = (0...Self.stops).map { NSNumber(value: Double($0) / Double(Self.stops)) }
        root.mask = sector
        setScale(scale)
    }

    func setScale(_ scale: CGFloat) {
        gel.setScale(scale)
        sector.contentsScale = scale
    }

    func setHost(_ host: NSView?) { gel.host = host }

    /// Lies on `pin`, the gel of one pin. Answers the gel left to draw, for `PinGel.draw` in the same transaction.
    /// `moving` is `PinGel.show`'s.
    func place(on pin: [PinGel.Shape], moving: Bool) -> PinGel? {
        shapes = pin.map { shape in
            var lit = shape
            lit.tint = shape.tint.lit
            return lit
        }
        return isDrawn ? lay(moving: moving) : nil
    }

    func makeSpare() -> Bool { isDrawn && gel.makeSpare() }

    /// Runs the light in step with every other thinking light, or puts it out, over `fade` seconds. With motion off it holds.
    func run(_ on: Bool, fade: CFTimeInterval) {
        let still = Settings.shared.motionScale == 0, running = Self.thinking(at: 0, still: still)
        let wanted = on && running.brightness > 0 ? running : nil
        guard wanted != light || runs != (wanted != nil && !still) else { return }
        let from = root.presentation()?.opacity ?? root.opacity
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        light = wanted
        runs = wanted != nil && !still
        if let wanted {
            draw()
            turn(to: wanted.turned)
            if runs { sector.add(Self.lap(on: sector), forKey: "think") } else { sector.removeAnimation(forKey: "think") }
        }
        root.opacity = Float(wanted?.brightness ?? 0)
        CATransaction.setCompletionBlock { [weak self] in self?.clearIfOut() }
        if fade > 0 {
            let change = CABasicAnimation(keyPath: "opacity")
            change.fromValue = from
            change.toValue = root.opacity
            change.duration = fade
            root.add(change, forKey: "fade")
        } else {
            root.removeAnimation(forKey: "fade")
        }
        CATransaction.commit()
    }

    /// Shows `held` and keeps it there, or no light.
    func show(_ held: CommentPinLook.Light?) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        light = held
        runs = false
        for (layer, key) in [(root, "fade"), (sector, "think")] { layer.removeAnimation(forKey: key) }
        root.opacity = Float(held?.brightness ?? 0)
        guard let held else { return clearIfOut() }
        turn(to: held.turned)
        if isDrawn { colourSector() } else { draw() }
    }

    /// The thinking light `time` seconds into thinking, as `run` turns it, or holds it with `still`.
    static func thinking(at time: Double, still: Bool) -> CommentPinLook.Light {
        let brightness = CGFloat(Settings.shared.data.ui.thinkingPinBrightness)
        guard !still else { return CommentPinLook.Light(turned: 0, evenness: 1, brightness: brightness * ThinkingBand.still) }
        return CommentPinLook.Light(turned: CGFloat(time / LiveMarksLayer.thinkingPeriod).truncatingRemainder(dividingBy: 1), brightness: brightness)
    }

    // MARK: Drawing

    private func draw() {
        isDrawn = true
        if let gel = lay(moving: false) { PinGel.draw([gel]) }
    }

    private func clearIfOut() {
        guard light == nil, isDrawn else { return }
        isDrawn = false
        sector.removeAnimation(forKey: "think")
        _ = gel.place([], drifting: false, within: nil, moving: false)
    }

    private func lay(moving: Bool) -> PinGel? {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        if let body = shapes.first?.rect {
            let side = body.width * Self.sectorSide
            sector.bounds = CGRect(x: 0, y: 0, width: side, height: side)
            sector.position = CGPoint(x: body.midX, y: body.midY)
            colourSector()
        }
        return gel.place(shapes, drifting: false, within: nil, moving: moving) ? gel : nil
    }

    // MARK: The sector

    /// The sector's layer as a share of the pin's width, so it covers the pin's tip at every turn.
    private static let sectorSide: CGFloat = 1.8
    private static let stops = 24

    /// Turns the sector's middle `turns` of the way round, clockwise from the top.
    private func turn(to turns: CGFloat) { sector.setAffineTransform(CGAffineTransform(rotationAngle: .pi * (1 + 2 * turns))) }

    private static func lap(on sector: CALayer) -> CABasicAnimation {
        let lap = CABasicAnimation(keyPath: "transform.rotation.z")
        lap.fromValue = Double.pi
        lap.toValue = 3 * Double.pi
        lap.duration = LiveMarksLayer.thinkingPeriod
        lap.repeatCount = .infinity
        lap.beginTime = sector.convertTime(LiveMarksLayer.thinkingEpoch, from: nil)
        return lap
    }

    /// Brightest in its middle and out at its ends, over more of the pin where the pin lies on something light.
    private func colourSector() {
        let share = 0.62 + 0.18 * Double(InkContrast.lightness(of: shapes.first?.tint.ground ?? 0))
        let look = SectorLook(share: share, evenness: light?.evenness ?? sectorLook?.evenness ?? 0)
        guard look != sectorLook else { return }
        sectorLook = look
        sector.colors = (0...Self.stops).map { stop -> CGColor in
            let out = min(abs(Double(stop) / Double(Self.stops) - 0.5) / (share / 2), 1)
            let alpha = CGFloat(0.5 + 0.5 * cos(.pi * out))
            return CGColor(gray: 1, alpha: alpha + (1 - alpha) * look.evenness)
        }
    }
}
