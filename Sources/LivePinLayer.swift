import AppKit
import QuartzCore

/// One live pin's layers, inside its mark's in `LiveMarksLayer`: its teardrop in the editor's own pin gel
/// (`EditorPins`), lit against the screen behind it instead of a picture, over its area's outline in the
/// same gel. Given a `CommentPinLook`, it shows the pin at that moment of its finish. The gel is kept in pieces,
/// so a pin costs what its light covers and not what its area does.
@MainActor
final class LivePinLayer {
    let root = CALayer()
    /// Inside the root, whose opacity is the marks' own: what a look fades.
    private let faded = CALayer()
    private let pins = EditorPins(clipped: false)
    private var lift: PinLift?
    /// The pointer's marker, over the pin's glass until that shows.
    private var flat: CALayer?
    private var look = CommentPinLook()
    /// How it is drawn while a hand or its springs have it. The next `show` draws it so.
    var box = LiveBoxLook()

    private static func corners(of pin: Pin) -> EditorCore.PinCorners? {
        pin.area.map { area in EditorCore.PinCorners(pin: pin, corners: [Pin.Corner.topLeft, .topRight, .bottomRight, .bottomLeft].map { $0.point(of: area) }) }
    }
    /// The brightness of the page a sample pin is on, which stands in for the screen behind it.
    private let page: (() -> LivePacket.Luminance?)?
    private var scale: CGFloat
    private var pin: LivePin?
    private var shown: EditorPins.Shown?
    /// How far its light has gone out, as that of a pin whose ask failed does.
    private var out: Tween?
    private var isOut = false
    private static let renumberFade: CFTimeInterval = 0.18

    /// `blooms` grows the teardrop out of its tip as it first shows, unless it is on its way from the pointer (`PinLift`).
    /// A pin that moved here from another surface does not grow again. A pin on a `page` never reads the screen.
    init(scale: CGFloat, host: NSView?, blooms: Bool, page: (() -> LivePacket.Luminance?)? = nil) {
        self.scale = scale
        self.page = page
        for layer in [root, faded] { layer.anchorPoint = .zero }
        root.addSublayer(faded)
        faded.addSublayer(pins.layer)
        pins.host = host
        pins.bloomsNumbered = blooms
        if page == nil { pins.screenRead = { [weak self] in self?.readScreen() } }
        setScale(scale)
    }

    func setScale(_ scale: CGFloat) {
        self.scale = scale
        pins.setScale(scale)
    }

    /// Shows `pin` in `look`, or as it last looked.
    func show(_ pin: LivePin, id: Mark.ID, in look: CommentPinLook? = nil, markStyle: MarkStyle) {
        let new = self.pin == nil, isRenumbered = self.pin.map { $0.number != pin.number } ?? false
        self.pin = pin
        if let look {
            self.look = look
            if look.light != nil || pins.light != nil { pins.lit().show(look.light) }
        }
        if new {
            pins.backdrop = screenBehind()
            if let lift = PinLift.of(id) { follow(lift, color: markStyle.pin.personColor) }
        }
        let drawn = box.sides == .zero ? pin : pin.put(at: pin.place.moved(by: box.sides))
        let outlined = pin.area == nil ? [] : [Pin(id: id, number: pin.number, place: drawn.place, comments: [])]
        let handles = box.handles > 0 ? outlined.compactMap(Self.corners) : []
        shown = EditorPins.Shown(placement: drawn.placement(id: id, markStyle.pin), outlined: outlined, selected: [], handles: handles,
                                 markStyle: markStyle, transform: .identity, size: size, raised: box.isRaised ? [id] : [], held: box.isHeld ? [id] : [],
                                 out: out?.value ?? 0, handleSize: box.handles, tipHasHandle: true, handleGlow: LiveBoxLook.handleGlow, lift: box.lift, lit: box.lit)
        if let shown { pins.show(shown) }
        placeFlat()
        if isRenumbered { pins.fadeFace(of: id, over: Self.renumberFade * Settings.shared.fadeScale) }
        faded.opacity = Float(self.look.opacity)
    }

    private func follow(_ lift: PinLift, color: SRGB) {
        pins.bloomsNumbered = false
        pins.lift = lift
        self.lift = lift
        if lift.flat > 0 {
            let flat = PinPointerMarker.layer(color: color, scale: scale * PinPointerMarker.pointerScale)
            faded.addSublayer(flat)
            self.flat = flat
        }
        lift.watch(self) { [weak self] in
            self?.placeFlat()
            self?.pins.stepped()
        }
    }

    private func placeFlat() {
        guard let lift, let pin else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        pins.layer.opacity = Float(lift.glass)
        guard let flat else { return }
        guard lift.flat > 0 else {
            flat.removeFromSuperlayer()
            self.flat = nil
            return
        }
        let grown = lift.size * lift.whole / PinPointerMarker.side
        flat.position = pin.tip.moved(by: lift.offset)
        flat.setAffineTransform(CGAffineTransform(rotationAngle: lift.turned).scaledBy(x: grown, y: grown))
        flat.opacity = Float(lift.flat)
    }

    /// Runs the thinking light in the teardrop, or puts it out, over `fade` seconds.
    func think(_ on: Bool, fade: CFTimeInterval) {
        guard on || pins.light != nil else { return }
        pins.lit().run(on, fade: fade)
    }

    /// Puts the pin's own light out, or back, over `fade` seconds.
    func goOut(_ isOut: Bool, fade: CFTimeInterval) {
        guard isOut != self.isOut else { return }
        self.isOut = isOut
        let out = out ?? Tween(initial: 0, ticks: .inkClock) { [weak self] in
            guard let self, var shown else { return }
            shown.out = $0
            self.shown = shown
            pins.show(shown)
        }
        self.out = out
        out.animate(to: isOut ? 1 : 0, duration: fade)
    }

    /// The tint its teardrop is drawn in.
    var tint: PinGel.Tint? { shown?.placement.drops.first.flatMap { pins.tint(of: $0.id) } }

    /// Makes one of the pictures the pin's gel will be drawn into. A finish calls it at each step, so the
    /// pictures for its fold are made one by one while the light spreads and not all in the fold's first step.
    func readyToFold() { pins.makeSpare() }

    /// A pin too small to see is gone.
    private var size: CGFloat { look.size < 0.01 ? 0 : look.size }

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
        if let page { return page() }
        guard let pin, let host = pins.host, let hostLayer = host.layer, let window = host.window else { return nil }
        let inHost = CGRect(origin: root.convert(pin.tip, to: hostLayer), size: .zero)
        let tip = StateReport.flipped(window.convertToScreen(host.convert(inHost, to: nil))).origin
        return InkBackdrop.shared.brightness(around: tip, reading: pin.tip)
    }

    /// The pin drawn flat in `color`, to lay over its gel as its ask is done.
    func twin(in color: SRGB, markStyle: MarkStyle) -> CALayer {
        let twin = CALayer()
        guard let pin else { return twin }
        var style = markStyle
        style.personColor = color
        style.pin.personColor = color
        if let area = pin.area {
            style.strokeWidth = markStyle.pin.gelOutline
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
