import AppKit
import QuartzCore

/// The thinking light of a pin: a slow tide of light round its rim (`LivePinTide`). It is a second drawing of the
/// pin's glass, its light alone, over the first and under the number, seen through a mask whose pictures Core Animation plays, so the
/// light costs the main thread next to nothing. The pin under it is dark meanwhile (`beneath`). A finish shows it at one moment (`CommentPinLook.Light`).
@MainActor
final class LivePinLight {
    let root = CALayer()
    /// The light's blue, and over it the white where it is strong.
    private let beams: [Beam]
    /// The pin's glass, for its light alone.
    private var shapes: [PinGel.Shape] = []
    /// What shows, or fades in. Nil while the light is out, or on its way out.
    private var light: CommentPinLook.Light?
    /// How bright the light is now.
    private var brightness: Tween?
    /// Whether Core Animation plays the light.
    private var runs = false
    /// Adds each piece of the tide before the one that plays ends.
    private var playing: Task<Void, Never>?
    /// Whether the glass is drawn, as it is until the light has faded out.
    private var isDrawn = false
    /// The light of the pin under this one, whose rim is dark while the light goes round it, and full of light in a finish.
    private(set) var beneath = PinGel.Shape.Light()
    /// Called when `beneath` changed, to draw the pin again.
    var beneathChanged: (() -> Void)?

    /// How much light the pin's glass gives off in each drawing. Less keeps its colour, and more turns white.
    static let glows: [CGFloat] = [0.35, 1]

    /// The light of the pin under `light`.
    static func beneath(_ light: CommentPinLook.Light) -> PinGel.Shape.Light {
        PinGel.Shape.Light(full: light.fullness, works: light.brightness * (1 - light.fullness))
    }

    /// Where the light on `pin` shows. The glass that melts into the pin reaches past it.
    static func seen(on pin: PinGel.Shape) -> CGRect {
        let side = pin.rect.width * 1.5 + 2 * PinGel.margins.margin(at: pin.height)
        return CGRect(x: pin.rect.midX - side / 2, y: pin.rect.midY - side / 2, width: side, height: side)
    }

    var isOn: Bool { light != nil }
    /// How bright the light that goes round is now.
    var shines: CGFloat { CGFloat(root.opacity) }

    init(scale: CGFloat, host: NSView?) {
        beams = Self.glows.map { Beam(glow: $0, scale: scale) }
        root.anchorPoint = .zero
        root.opacity = 0
        root.sublayers = beams.map(\.root)
        setHost(host)
        setScale(scale)
    }

    deinit { playing?.cancel() }

    func setScale(_ scale: CGFloat) {
        for beam in beams {
            beam.gel.setScale(scale)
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
            stop()
            if runs { play() } else { hold(wanted.time) }
        } else {
            playing?.cancel()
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
        stop()
        brightness?.stop()
        brightness = nil
        if let held {
            hold(held.time)
            if !isDrawn { draw() }
        }
        shine(held?.brightness ?? 0)
        clearIfOut()
    }

    /// The thinking light `time` seconds into thinking, as `run` plays it, or as it stands with `still`.
    static func thinking(at time: Double, still: Bool) -> CommentPinLook.Light {
        CommentPinLook.Light(time: still ? nil : time, brightness: CGFloat(Settings.shared.data.ui.thinkingPinBrightness))
    }

    private func shine(_ brightness: CGFloat) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let wanted = Self.beneath(CommentPinLook.Light(fullness: light?.fullness ?? 0, brightness: brightness))
        root.opacity = Float(wanted.works)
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
        stop()
        for beam in beams {
            _ = beam.gel.place([], within: nil, moving: false)
        }
    }

    private func lay(moving: Bool) -> [PinGel] {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        // Only what the mask shows is drawn.
        let seen = shapes.first.map(Self.seen)
        return beams.filter { beam in
            if let seen {
                beam.mask.bounds = CGRect(origin: .zero, size: seen.size)
                beam.mask.position = CGPoint(x: seen.midX, y: seen.midY)
            }
            let lit = shapes.map { shape in
                var lit = shape
                lit.light = PinGel.Shape.Light(glow: beam.glow, works: 1)
                return lit
            }
            return beam.gel.place(lit, within: seen, moving: moving)
        }.map(\.gel)
    }

    // MARK: The mask

    /// Shows the tide `time` seconds into thinking, or as it stands still with nil.
    private func hold(_ time: Double?) {
        let strengths = LivePinTide(Settings.shared.data.ui).strengths(at: time)
        for (beam, range) in zip(beams, LivePinTide.shown) { beam.mask.contents = LivePinTide.mask(of: strengths, showing: range) }
    }

    /// Seconds into thinking. The epoch is read first, since its first reader sets it.
    private static var now: Double {
        let epoch = LiveMarksLayer.thinkingEpoch
        return CACurrentMediaTime() - epoch
    }

    /// Plays the tide from now on, in step with every other light. Each piece is added as the one before it starts, a whole
    /// piece ahead. After a long stall it goes on from the piece it should be in.
    private func play() {
        hold(Self.now)
        playing = Task { [weak self] in
            var index = LivePinTide.piece(at: Self.now)
            while !Task.isCancelled {
                let masks = await LivePinTide(Settings.shared.data.ui).masks(over: index)
                guard !Task.isCancelled, self != nil else { return }
                self?.add(masks, over: index)
                index = max(index + 1, LivePinTide.piece(at: Self.now))
                let wait = Double(index - 1) * LivePinTide.piece - Self.now
                // The clock that stops while the Mac sleeps, as Core Animation's does.
                if wait > 0 { try? await Task.sleep(for: .seconds(wait), clock: .suspending) }
            }
        }
    }

    private func add(_ masks: [[CGImage]], over index: Int) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        for (beam, pictures) in zip(beams, masks) {
            let piece = CAKeyframeAnimation(keyPath: "contents")
            piece.values = pictures
            piece.duration = LivePinTide.piece
            piece.beginTime = beam.mask.convertTime(LiveMarksLayer.thinkingEpoch + Double(index) * LivePinTide.piece, from: nil)
            // It holds its end until the next one, added later, covers it.
            piece.fillMode = .forwards
            piece.isRemovedOnCompletion = false
            beam.mask.add(piece, forKey: Self.keys[index % 2])
        }
    }

    private func stop() {
        playing?.cancel()
        playing = nil
        for mask in beams.map(\.mask) { Self.keys.forEach(mask.removeAnimation) }
    }

    private static let keys = ["tide", "next tide"]

    /// One drawing of the glass's light, seen through a mask of its own.
    @MainActor
    private struct Beam {
        let root = CALayer(), mask = CALayer()
        let gel: PinGel
        /// How much light the glass gives off in it (`glows`).
        let glow: CGFloat

        init(glow: CGFloat, scale: CGFloat) {
            self.glow = glow
            gel = PinGel(scale: scale, name: "pin light")
            gel.isLight = true
            root.anchorPoint = .zero
            root.addSublayer(gel)
            root.mask = mask
        }
    }
}
