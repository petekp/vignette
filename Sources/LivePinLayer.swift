import AppKit
import QuartzCore

/// One live pin's layers, inside its mark's in `LiveMarksLayer`: its teardrop in the editor's own pin gel
/// (`EditorPins`), lit against the screen behind it instead of a picture, over its area's outline in the
/// same gel. The gel is kept in pieces, so a pin costs what its light covers and not what its area does
/// (`docs/live-pin-cost-2026-12-23.md`).
@MainActor
final class LivePinLayer {
    let root = CALayer()
    private let pins = EditorPins(clipped: false, inPieces: true)
    private var scale: CGFloat
    private var pin: LivePin?
    private var shown: EditorPins.Shown?

    /// `blooms` grows the teardrop out of its tip as it first shows. A pin that moved here from another
    /// surface does not grow again.
    init(scale: CGFloat, host: NSView?, blooms: Bool) {
        self.scale = scale
        root.anchorPoint = .zero
        root.addSublayer(pins.layer)
        pins.host = host
        pins.bloomsNumbered = blooms
        pins.screenRead = { [weak self] in self?.readScreen() }
        setScale(scale)
    }

    func setScale(_ scale: CGFloat) {
        self.scale = scale
        pins.setScale(scale)
    }

    func show(_ pin: LivePin, id: Mark.ID, markStyle: MarkStyle) {
        let new = self.pin == nil
        self.pin = pin
        if new { pins.backdrop = screenBehind() }
        let outlined = pin.area == nil ? [] : [Pin(id: id, number: pin.number, place: pin.place, comments: [])]
        shown = EditorPins.Shown(placement: pin.placement(id: id, markStyle.pin), outlined: outlined, drifting: [], selected: [], handles: nil,
                                 markStyle: markStyle, transform: .identity)
        if let shown { pins.show(shown) }
    }

    /// Chooses the pin's edge again from the screen behind it, once that was read again or its window has
    /// come to rest somewhere else. It redraws the pin, so it is not for each step of a window's move.
    func readScreen() {
        pins.backdrop = screenBehind()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if let shown { pins.show(shown) }
        CATransaction.commit()
    }

    /// The brightness of the display under the pin's tip, in the pin's own coordinates.
    private func screenBehind() -> LivePacket.Luminance? {
        guard let pin, let host = pins.host, let hostLayer = host.layer, let window = host.window else { return nil }
        let inHost = CGRect(origin: root.convert(pin.tip, to: hostLayer), size: .zero)
        let tip = StateReport.flipped(window.convertToScreen(host.convert(inHost, to: nil))).origin
        return InkBackdrop.shared.brightness(around: tip, reading: pin.tip)
    }

    /// The whole teardrop's outline, which the thinking light laps: the drawn one's, unless the pin is still growing in.
    func teardropOutline(_ style: PinStyle) -> CGPath? {
        guard let pin else { return nil }
        let drawn = shown?.placement.drops.first.flatMap { pins.teardrop(of: $0.id)?.shape }
        if let drawn, drawn.square == pin.square(style) { return drawn.body }
        return pin.teardrop(style).body
    }

    /// The pin drawn flat in `color`, to lay over its gel as its ask is done.
    func twin(in color: SRGB, markStyle: MarkStyle) -> CALayer {
        let twin = CALayer()
        guard let pin else { return twin }
        var style = markStyle
        style.personColor = color
        style.pin.personColor = color
        if let area = pin.area {
            style.strokeWidth = markStyle.pin.gelRod
            let outline = ShapeMarkLayer(scale: scale)
            outline.show(Mark(geometry: .rectangle(area)), pointScale: 1, markStyle: style)
            twin.addSublayer(outline.root)
        }
        let teardrop = PinLayer(scale: scale)
        teardrop.show(pin.teardrop(style.pin), maker: .person, pointScale: 1, markStyle: style)
        twin.addSublayer(teardrop.root)
        return twin
    }
}
