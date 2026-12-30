import AppKit
import QuartzCore

/// The thinking light of a pin: a point of light with a tail that goes round its rim once a beat. It is a second drawing of the
/// pin's glass, its light alone, over the first and under the number, seen through a mask Core Animation turns, so the light
/// costs the main thread nothing. The pin under it is dark meanwhile (`beneath`). A finish shows it at one moment (`CommentPinLook.Light`).
@MainActor
final class LivePinLight {
    let root = CALayer()
    /// The light's blue tail, and over it the white point it draws out.
    private let beams: [Beam]
    /// The pin's glass, for its light alone.
    private var shapes: [PinGel.Shape] = []
    /// What shows, or fades in. Nil while the light is out, or on its way out.
    private var light: CommentPinLook.Light?
    /// How bright the light is now.
    private var brightness: Tween?
    /// Whether Core Animation turns the light.
    private var runs = false
    /// Whether the glass is drawn, as it is until the light has faded out.
    private var isDrawn = false
    /// The light of the pin under this one, whose rim is dark while the light goes round it, and full of light in a finish.
    private(set) var beneath = PinGel.Shape.Light()
    /// Called when `beneath` changed, to draw the pin again.
    var beneathChanged: (() -> Void)?

    var isOn: Bool { light != nil }
    /// How bright the light that goes round is now.
    var shines: CGFloat { CGFloat(root.opacity) }

    init(scale: CGFloat, host: NSView?) {
        beams = [Beam(glow: 0.35, from: 0, scale: scale), Beam(glow: 1, from: 0.35, scale: scale)]
        root.anchorPoint = .zero
        root.opacity = 0
        root.sublayers = beams.map(\.root)
        setHost(host)
        setScale(scale)
    }

    func setScale(_ scale: CGFloat) {
        for beam in beams {
            beam.gel.setScale(scale)
            beam.sector.contentsScale = scale
        }
    }

    func setHost(_ host: NSView?) { beams.forEach { $0.gel.host = host } }

    /// Lies on `pin`, the gel of one pin. Answers the gels left to draw, for `PinGel.draw` in the same transaction.
    /// `moving` is `PinGel.show`'s.
    func place(on pin: [PinGel.Shape], moving: Bool) -> [PinGel] {
        shapes = pin
        return isDrawn ? lay(moving: moving) : []
    }

    func makeSpare() -> Bool { isDrawn && beams.contains { $0.gel.makeSpare() } }

    /// Runs the light in step with every other thinking light, or puts it out, over `fade` seconds. With motion off it holds.
    func run(_ on: Bool, fade: CFTimeInterval) {
        let still = Settings.shared.motionScale == 0, running = Self.thinking(at: 0, still: still)
        let wanted = on && running.brightness > 0 ? running : nil
        guard wanted != light || runs != (wanted != nil && !still) else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        light = wanted
        runs = wanted != nil && !still
        if let wanted {
            draw()
            turn(to: wanted.turned)
            for sector in beams.map(\.sector) {
                if runs { sector.add(Self.lap(on: sector), forKey: "think") } else { sector.removeAnimation(forKey: "think") }
            }
        }
        let brightness = brightness ?? Tween(initial: 0, ticks: .inkClock) { [weak self] in self?.shine($0) }
        self.brightness = brightness
        brightness.animate(to: wanted?.brightness ?? 0, duration: fade) { [weak self] in self?.clearIfOut() }
    }

    /// Shows `held` and keeps it there, or no light.
    func show(_ held: CommentPinLook.Light?) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        light = held
        runs = false
        beams.forEach { $0.sector.removeAnimation(forKey: "think") }
        brightness?.stop()
        brightness = nil
        if let held {
            turn(to: held.turned)
            if !isDrawn { draw() }
        }
        shine(held?.brightness ?? 0)
        clearIfOut()
    }

    /// The thinking light `time` seconds into thinking, as `run` turns it, or holds it at the upper left with `still`.
    static func thinking(at time: Double, still: Bool) -> CommentPinLook.Light {
        let brightness = CGFloat(Settings.shared.data.ui.thinkingPinBrightness)
        guard !still else { return CommentPinLook.Light(turned: 0.88, brightness: brightness) }
        return CommentPinLook.Light(turned: CGFloat(time / LiveMarksLayer.thinkingPeriod).truncatingRemainder(dividingBy: 1), brightness: brightness)
    }

    private func shine(_ brightness: CGFloat) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let fullness = light?.fullness ?? 0, goesRound = brightness * (1 - fullness)
        root.opacity = Float(goesRound)
        let wanted = PinGel.Shape.Light(full: fullness, works: goesRound)
        guard wanted != beneath else { return }
        beneath = wanted
        beneathChanged?()
    }

    // MARK: Drawing

    private func draw() {
        isDrawn = true
        PinGel.draw(lay(moving: false))
    }

    private func clearIfOut() {
        guard light == nil, isDrawn else { return }
        isDrawn = false
        for beam in beams {
            beam.sector.removeAnimation(forKey: "think")
            _ = beam.gel.place([], within: nil, moving: false)
        }
    }

    private func lay(moving: Bool) -> [PinGel] {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        return beams.filter { beam in
            if let body = shapes.first?.rect {
                let side = body.width * 1.5 + 2 * PinGel.margins.margin(at: shapes[0].height)
                beam.sector.bounds = CGRect(x: 0, y: 0, width: side, height: side)
                beam.sector.position = CGPoint(x: body.midX, y: body.midY)
            }
            let lit = shapes.map { shape in
                var lit = shape
                lit.light = PinGel.Shape.Light(glow: beam.glow, works: 1)
                return lit
            }
            return beam.gel.place(lit, within: nil, moving: moving)
        }.map(\.gel)
    }

    // MARK: The mask

    /// Turns the light `turns` of the way round, clockwise from the top.
    private func turn(to turns: CGFloat) {
        beams.forEach { $0.sector.setAffineTransform(CGAffineTransform(rotationAngle: .pi * (1 + 2 * turns))) }
    }

    private static func lap(on sector: CALayer) -> CABasicAnimation {
        let lap = CABasicAnimation(keyPath: "transform.rotation.z")
        lap.fromValue = Double.pi
        lap.toValue = 3 * Double.pi
        lap.duration = LiveMarksLayer.thinkingPeriod
        lap.repeatCount = .infinity
        lap.beginTime = sector.convertTime(LiveMarksLayer.thinkingEpoch, from: nil)
        return lap
    }

    /// One drawing of the glass's light, seen through a mask that turns.
    @MainActor
    private struct Beam {
        let root = CALayer(), sector = CAGradientLayer()
        let gel: PinGel
        /// How much light the glass gives off in it. Less keeps its colour, and more turns white.
        let glow: CGFloat

        private static let stops = 72

        /// It shows where the light is stronger than `start` of what it is at its point.
        init(glow: CGFloat, from start: Double, scale: CGFloat) {
            self.glow = glow
            gel = PinGel(scale: scale, name: "pin light")
            gel.isLight = true
            root.anchorPoint = .zero
            root.addSublayer(gel)
            sector.type = .conic
            sector.startPoint = CGPoint(x: 0.5, y: 0.5)
            sector.endPoint = CGPoint(x: 0.5, y: 0)
            let places = (0...Self.stops).map { Double($0) / Double(Self.stops) }
            sector.locations = places.map { NSNumber(value: $0) }
            sector.colors = places.map { place in
                let strength = min(max(LivePinLight.strength(at: place) - start, 0) / (1 - start) / Double(glow), 1)
                return CGColor(gray: 1, alpha: CGFloat(pow(strength, 1 / 2.2)))
            }
            root.mask = sector
        }
    }

    /// How strong the light is `place` of the way round the mask: a point at its middle, with a tail behind it that has
    /// gone out where the mask's ends meet.
    private static func strength(at place: Double) -> Double {
        let ahead = place - 0.5, end = exp(-5.0)
        return ahead > 0 ? exp(-pow(ahead * 12, 2)) : (exp(ahead * 10) - end) / (1 - end)
    }
}
