import AppKit
import QuartzCore
import SwiftUI

/// A sent comment's pins on the top left corner of its card, over all the card shows. They are never in its picture,
/// its drawing or what it copies and sends. Laid over the card at the card's size.
struct SentPinsCorner: NSViewRepresentable {
    let pins: SentPins
    let markStyle: MarkStyle
    /// Whether motion is off. A change redraws the pins, so a light that turns stops, and one that holds turns again.
    let still: Bool

    func makeNSView(context: Context) -> SentPinsCornerView { SentPinsCornerView() }
    func updateNSView(_ view: SentPinsCornerView, context: Context) { view.show(pins, markStyle: markStyle, still: still) }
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
    private var shown: (pins: SentPins, markStyle: MarkStyle, still: Bool, landed: SentPinsFlight)?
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

    /// The share of the thinking light the pins have now.
    var lit: CGFloat {
        let full = Settings.shared.data.ui.thinkingPinBrightness
        return full > 0 ? (layers?.light?.shines ?? 0) / CGFloat(full) : 0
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

    func show(_ pins: SentPins, markStyle: MarkStyle, still: Bool) {
        guard shown?.pins != pins || shown?.markStyle != markStyle || shown?.still != still else { return }
        shown = (pins, markStyle, still, SentPinsFlight(landed: pins.numbers, at: Self.tip, tint: pins.tint, style: markStyle.pin))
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
        if let from = shown.pins.fadesInFrom { fadeIn(layers.root, from: from) }
        if case .folding(let from) = shown.pins.phase, shown.pins.landsAt == nil {
            // Until it begins, the pins are as they were.
            SentPinsClock.shared.run(self) { [weak self] in self?.step(at: $0, from: from) ?? [] }
        } else {
            SentPinsClock.shared.run(self, nil)
            if fold != nil { layers.light?.show(nil) }
            fold = nil
        }
        guard fold == nil else { return }
        PinGel.draw(layers.place(shown.landed.look(), own: shown.pins.numbers, markStyle: shown.markStyle, moving: false))
        // Out of sight while the flight draws the pins, so it looks the same as the flight's when these take over.
        think(shown.pins.phase.isLit)
    }

    /// Takes as long as the pins on the windows take to fade out, so one goes as the other comes.
    private func fadeIn(_ root: CALayer, from: TimeInterval) {
        guard CACurrentMediaTime() < from + LiveMarksLayer.doneFade else { return }
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0
        fade.toValue = 1
        fade.beginTime = root.convertTime(from, from: nil)
        fade.duration = LiveMarksLayer.doneFade
        fade.fillMode = .backwards
        root.add(fade, forKey: "fades in")
    }

    // MARK: The thinking light

    private func think(_ on: Bool) {
        guard let layers, on || layers.light != nil else { return }
        layers.lit().run(on, fade: LiveMarksLayer.thinkingFade * Settings.shared.fadeScale)
    }

    // MARK: The fold

    private func step(at now: CFTimeInterval, from: TimeInterval) -> [PinGel] {
        guard let shown, let layers, now >= from else {
            _ = layers?.makeSpare()
            return []
        }
        let motion = Settings.shared.motionScale, still = motion == 0
        let start = fold?.start ?? {
            var light = LivePinLight.thinking(at: from - LiveMarksLayer.thinkingEpoch, still: still)
            if layers.light?.isOn != true { light.brightness = 0 }
            return CommentFinish.Start(light: light, bloom: Settings.shared.data.ui.pinBloomDuration)
        }()
        fold = (from, start)
        let look = CommentFinish.foldBack.look(at: still ? now - from : (now - from) / motion, from: start, still: still)
        layers.lit().show(look.light)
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
