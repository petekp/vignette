import AppKit
import QuartzCore

/// One live pin's layers, inside its mark's in `LiveMarksLayer`: its teardrop in the editor's own pin gel
/// (`EditorPins`), lit against the screen behind it instead of a picture, over its area's outline. The
/// outline is drawn flat in the gel's colour: as gel it takes a surface as big as the area
/// (`docs/live-pin-cost-2026-12-23.md`).
@MainActor
final class LivePinLayer {
    let root = CALayer()
    private let pins = EditorPins(clipped: false)
    private let border = CAShapeLayer(), outline = CAShapeLayer()
    private var scale: CGFloat
    private var pin: LivePin?
    private var shown: EditorPins.Shown?

    /// `blooms` grows the teardrop out of its tip as it first shows. A pin that moved here from another
    /// surface does not grow again.
    init(scale: CGFloat, host: NSView?, blooms: Bool) {
        self.scale = scale
        root.anchorPoint = .zero
        for shape in [border, outline] {
            shape.anchorPoint = .zero
            shape.fillColor = nil
            shape.lineJoin = .round
            root.addSublayer(shape)
        }
        root.addSublayer(pins.layer)
        pins.host = host
        pins.bloomsNumbered = blooms
        pins.screenRead = { [weak self] in self?.readScreen() }
        pins.edgesStepped = { [weak self] in self?.colourOutline() }
        setScale(scale)
    }

    func setScale(_ scale: CGFloat) {
        self.scale = scale
        for shape in [border, outline] { shape.contentsScale = scale }
        pins.setScale(scale)
    }

    func show(_ pin: LivePin, id: Mark.ID, markStyle: MarkStyle) {
        let new = self.pin == nil
        self.pin = pin
        if new { pins.backdrop = screenBehind() }
        shown = EditorPins.Shown(placement: pin.placement(id: id, markStyle.pin), outlined: [], drifting: [], selected: [], handles: nil,
                                 markStyle: markStyle, transform: .identity)
        redraw()
    }

    private func redraw() {
        guard let shown else { return }
        pins.show(shown)
        let ui = Settings.shared.data.ui
        let path = pin?.area.map { CGPath(rect: $0, transform: nil) }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        border.path = path
        border.lineWidth = shown.markStyle.pin.gelRod + 2 * ui.pinGelBorder
        border.strokeColor = CGColor(gray: 1, alpha: ui.pinGelBorderOpacity)
        outline.path = path
        outline.lineWidth = shown.markStyle.pin.gelRod
        CATransaction.commit()
        colourOutline()
    }

    /// The outline takes the teardrop's edge, and fades with it.
    private func colourOutline() {
        guard let id = shown?.placement.drops.first?.id, let tint = pins.teardrop(of: id)?.tint else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        outline.strokeColor = tint.flat.cgColor
        CATransaction.commit()
    }

    /// Chooses the pin's edge again from the screen behind it, once that was read again or its window has
    /// come to rest somewhere else. It redraws the pin, so it is not for each step of a window's move.
    func readScreen() {
        pins.backdrop = screenBehind()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        redraw()
        CATransaction.commit()
    }

    /// The brightness of the display under the pin's tip, in the pin's own coordinates.
    private func screenBehind() -> LivePacket.Luminance? {
        guard let pin, let host = pins.host, let hostLayer = host.layer, let window = host.window else { return nil }
        let inHost = CGRect(origin: root.convert(pin.tip, to: hostLayer), size: .zero)
        let tip = StateReport.flipped(window.convertToScreen(host.convert(inHost, to: nil))).origin
        return InkBackdrop.shared.brightness(around: tip, reading: pin.tip)
    }

    /// The teardrop's outline, which the thinking light laps.
    func teardropOutline(_ style: PinStyle) -> CGPath? { pin?.teardrop(style).body }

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

extension PinGel.Tint {
    /// The gel's body colour as `gelLight` lights it away from a glint: 0.8 of the hue at the light edge,
    /// and the deep colour at the deep one.
    var flat: SRGB {
        let deep = deep ?? color
        func mix(_ light: CGFloat, _ deep: CGFloat) -> CGFloat { light * 0.8 * (1 - deepness) + deep * deepness }
        return SRGB(red: mix(color.red, deep.red), green: mix(color.green, deep.green), blue: mix(color.blue, deep.blue))
    }
}
