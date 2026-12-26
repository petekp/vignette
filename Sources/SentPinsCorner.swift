import AppKit
import QuartzCore
import SwiftUI

/// A sent comment's pins on the top left corner of its card, over all the card shows. They are never in its picture,
/// its drawing or what it copies and sends. Laid over the card at the card's size.
struct SentPinsCorner: NSViewRepresentable {
    let pins: SentPins
    let markStyle: MarkStyle

    func makeNSView(context: Context) -> SentPinsCornerView { SentPinsCornerView() }
    func updateNSView(_ view: SentPinsCornerView, context: Context) { view.show(pins, markStyle: markStyle) }
}

final class SentPinsCornerView: NSView {
    /// The pin's tip, from the card's top left corner with y down.
    static let tip = CGPoint(x: -16, y: 15)
    /// Too faint to change a pixel, and yet drawn, so the pins can take their flight's place in one frame.
    private static let allButClear: Float = 0.001

    private static let all = NSHashTable<SentPinsCornerView>.weakObjects()

    /// The view that draws the pins of the send `request`, while its card is in the column.
    static func drawing(_ request: String) -> SentPinsCornerView? {
        all.allObjects.first { $0.shown?.pins.request == request && $0.window?.isVisible == true }
    }

    private var layers: SentPinsLayer?
    private var band: ThinkingBand?
    private var light: LivePinLight?
    private var shown: (pins: SentPins, markStyle: MarkStyle, landed: SentPinsFlight)?
    /// The fold under way: when it began, and the light it began with.
    private var fold: (from: TimeInterval, start: CommentFinish.Start)?

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.masksToBounds = false
        Self.all.add(self)
    }

    /// Where the tip is drawn now, in global top-left points.
    var tipOnScreen: CGPoint? {
        guard let window else { return nil }
        return StateReport.flipped(window.convertToScreen(convert(CGRect(origin: Self.tip, size: .zero), to: nil))).origin
    }

    /// Shows the pins, or hides them, in the frame their flight's copy goes or comes.
    func showInFlightsPlace(_ on: Bool) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layers?.root.opacity = on ? 1 : Self.allButClear
        CATransaction.commit()
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    isolated deinit { SentPinsClock.shared.run(self, nil) }

    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func show(_ pins: SentPins, markStyle: MarkStyle) {
        guard shown?.pins != pins || shown?.markStyle != markStyle else { return }
        shown = (pins, markStyle, SentPinsFlight(landed: pins.numbers, at: Self.tip, tint: pins.tint, style: markStyle.pin))
        if window != nil { draw() }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil { SentPinsClock.shared.run(self, nil) } else { draw() }
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        guard let window else { return }
        layers?.setScale(window.backingScaleFactor)
    }

    private func draw() {
        guard let shown, let window, let layer else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let layers = layers ?? {
            let made = SentPinsLayer(scale: window.backingScaleFactor, host: self)
            layer.addSublayer(made.root)
            self.layers = made
            return made
        }()
        layers.root.opacity = shown.pins.landsAt == nil ? 1 : Self.allButClear
        if case .folding(let from) = shown.pins.phase, shown.pins.landsAt == nil {
            // Until it begins, the pins are as they were.
            SentPinsClock.shared.run(self) { [weak self] in self?.step(at: $0, from: from) ?? [] }
        } else {
            SentPinsClock.shared.run(self, nil)
            fold = nil
            light?.root.opacity = 0
        }
        guard fold == nil else { return }
        PinGel.draw(layers.place(shown.landed.look(), own: shown.pins.numbers, markStyle: shown.markStyle, moving: false))
        think(shown.pins.phase != .waiting && shown.pins.phase != .ended && shown.pins.landsAt == nil)
    }

    // MARK: The thinking light

    /// Core Animation runs the light, so it costs the main thread nothing.
    private func think(_ on: Bool) {
        guard let shown, let layers, let window else { return }
        let look = ThinkingBand.Look(Settings.shared.data.ui, lineWidth: shown.markStyle.pin.gelRod)
        guard on, look.brightness > 0 else {
            if let band { fade(band, to: 0) { band.removeFromSuperlayer() } }
            band = nil
            return
        }
        guard band?.look != look else { return }
        band?.removeFromSuperlayer()
        let made = ThinkingBand(along: shown.landed.teardrop.body, loops: true, look: look, scale: window.backingScaleFactor,
                                still: Settings.shared.motionScale == 0)
        layers.root.addSublayer(made)
        if band == nil { fade(made, from: 0, to: made.opacity) }
        band = made
    }

    private func fade(_ layer: CALayer, from: Float? = nil, to: Float, done: @escaping () -> Void = {}) {
        let duration = LiveMarksLayer.thinkingFade * Settings.shared.fadeScale
        guard duration > 0 else { return done() }
        CATransaction.begin()
        CATransaction.setCompletionBlock(done)
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = from ?? layer.presentation()?.opacity ?? layer.opacity
        fade.toValue = to
        fade.duration = duration
        layer.opacity = to
        layer.add(fade, forKey: "fade")
        CATransaction.commit()
    }

    // MARK: The fold

    private func step(at now: CFTimeInterval, from: TimeInterval) -> [PinGel] {
        guard let shown, let layers, let window, now >= from else {
            _ = layers?.makeSpare()
            return []
        }
        let motion = Settings.shared.motionScale, still = motion == 0, style = shown.markStyle.pin, teardrop = shown.landed.teardrop
        let start = fold?.start ?? {
            var light = LivePinLight.thinking(at: from - LiveMarksLayer.thinkingEpoch, on: teardrop, style: style, still: still)
            light.brightness = band == nil ? 0 : light.brightness
            return CommentFinish.Start(light: light, bloom: Settings.shared.data.ui.pinBloomDuration)
        }()
        if fold == nil {
            fold = (from, start)
            band?.removeFromSuperlayer()
            band = nil
        }
        let look = CommentFinish.foldBack.look(at: still ? now - from : (now - from) / motion, from: start, still: still)
        let light = light ?? LivePinLight()
        if light.root.superlayer == nil { layers.root.addSublayer(light.root) }
        self.light = light
        light.show(look.light, on: teardrop, size: look.size, style: style, scale: window.backingScaleFactor)
        layers.root.opacity = Float(look.opacity)
        guard look.size > 0.01, look.opacity > 0 else {
            layers.root.opacity = 0
            SentPinsClock.shared.run(self, nil)
            return []
        }
        if look.size == 1 { _ = layers.makeSpare() }
        return layers.place(shown.landed.look().grown(to: look.size, from: Self.tip), own: shown.pins.numbers, markStyle: shown.markStyle, moving: look.size < 1)
    }
}
