import AppKit
import QuartzCore

/// A flight's pins in gel, so a pin keeps one material between a card and the editor: the card draws
/// its pins flat and the editor in gel (`EditorPins`). On the way to the editor the gel comes in under
/// the flat body over the first half of the flight, and the flat body goes over the second half, so
/// the pin is never see-through and lands all gel. The way home turns the same way back. The gel is
/// drawn at the editor's scale and shrinks with the picture, so its sheets keep one size through
/// the flight instead of being made again on every frame.
extension MarkLayers {
    struct PinBody {
        let teardrop: PinTeardrop
        let maker: PinMaker
        let resolved: Bool
        /// The pin's area, in px, or nil for a point pin or a cluster.
        var area: CGRect? = nil
    }

    /// The turn of a flight's pins from the edges `from` gave them to those `backdrop` gives. It takes what is left of
    /// the flight, so it ends as the pins land, however late the picture came.
    struct EdgeTurn {
        let from: LivePacket.Luminance?
        /// How far the flight had come at the turn's last step.
        var progress: CGFloat
        /// How much of the turn is over, from 0 to 1.
        private(set) var done: CGFloat = 0

        init(from: LivePacket.Luminance?, progress: CGFloat) {
            self.from = from
            self.progress = progress
        }

        /// Never turns back: a flight's spring passes its target and dips short of it before it rests.
        mutating func advance(to progress: CGFloat) {
            if progress >= 1 { done = 1 }
            guard progress > self.progress, progress < 1 else { return }
            done += (1 - done) * (progress - self.progress) / (1 - self.progress)
            self.progress = progress
        }
    }

    /// Goes on with the turn of `old`, whose flight was aimed again and carries these marks now.
    func takeTurn(of old: MarkLayers) {
        guard let turn = old.edgeTurn else { return }
        backdrop = old.backdrop
        zoom = old.zoom
        edgeTurn = turn
    }

    /// The flight's picture arrived. Pins that already show turn to the edges it gives them. This takes only the brightness
    /// the decode kept: reading the picture here would hold up the flight.
    func takeBrightness() {
        guard !pinBodies.isEmpty, let pinGrowth, let drawing, let arrived = Thumbnailer.luminance(under: drawing, in: nil),
              arrived.cells != backdrop?.cells else { return }
        let progress = zoom.map(pinGrowth.progress(atZoom:))
        edgeTurn = progress.map { EdgeTurn(from: backdrop, progress: $0) }
        backdrop = arrived
        // No frame of the flight is left to draw them.
        if progress == 1 { growPins() }
    }

    /// Gives the glass the picture its pins fly over, which the editor's bends once they land.
    func bend(_ picture: CGImage?) {
        behind.onStep = { [weak self] in self?.growPins() }
        behind.show(picture, pixels: pixels.bounds.size)
        layBehind()
    }

    /// The flight's picture arrived, or a larger decode of it.
    func takePicture(_ image: NSImage) {
        guard pinGrowth != nil, !pinBodies.isEmpty else { return }
        bend(image.picture)
    }

    /// Takes the marks the pins lie on at the editor's size.
    func layBehind() {
        guard let pinGrowth, let drawing, let markStyle, let wholeShow, let layout = shown?.layout else { return }
        let editor = pinGrowth.editor, growth = pinGrowth.growth(atZoom: editor.zoom, pointScale: drawing.pointScale)
        let marks = PinBackdrop.Marks(marks: drawing.marks, pixels: drawing.pixels, pointScale: drawing.pointScale, style: wholeShow.style,
                                      markStyle: markStyle, zoom: editor.zoom * contentsScale) { mark in
            guard case .text(let text) = mark.geometry else { return mark.shapeExtent ?? .null }
            return layout(text, mark).box
        }
        _ = behind.lie(under: pinBodies.map { $0.teardrop.square.applying(Self.scaling(about: $0.teardrop.tip, by: max(growth, 1))) }, over: marks)
    }

    /// Puts the gel under the pins once the flight has an editor's end.
    func wearGel() {
        guard let gel = makeGel() else { return }
        // The pins' layers are the last ones `show` puts in.
        layer.insertSublayer(gel, at: UInt32(max(0, (layer.sublayers?.count ?? 0) - pinBodies.count)))
    }

    /// The gel, made now if the flight has an editor's end and pins, and has none yet; nil when it has
    /// one already or wants none.
    func makeGel() -> PinGel? {
        guard drawsPins, pinGrowth != nil, gel == nil, !pinBodies.isEmpty else { return nil }
        let gel = PinGel(scale: contentsScale, name: "flight")
        gel.host = host
        gel.opacity = 0
        self.gel = gel
        return gel
    }

    /// How much of the gel shows when the flight is `share` of the way to the editor.
    static func gelOpacity(_ share: CGFloat) -> CGFloat { min(max(share * 2, 0), 1) }

    /// How much of a flat pin's body shows when the flight is `share` of the way to the editor.
    static func bodyOpacity(gelShare share: CGFloat) -> CGFloat { min(max((1 - share) * 2, 0), 1) }

    /// Draws the pins' bodies in gel, `growth` times their drawn size about their tips, `share` of the
    /// way to the editor. Each takes the edge the editor gives it, judged at the editor's size.
    func showGel(growth: CGFloat, share: CGFloat) {
        guard let gel, let markStyle, let pinGrowth else { return }
        let editor = pinGrowth.editor
        guard editor.zoom > 0 else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        // The marks' layer runs in image px; the gel's, in the editor's points.
        gel.setAffineTransform(CGAffineTransform(scaleX: 1 / editor.zoom, y: 1 / editor.zoom))
        gel.opacity = Float(Self.gelOpacity(share))
        CATransaction.commit()
        guard share > 0 else { return }
        let atEditor = pinGrowth.growth(atZoom: editor.zoom, pointScale: drawing?.pointScale ?? 1)
        if let zoom { edgeTurn?.advance(to: pinGrowth.progress(atZoom: zoom)) }
        let shapes = pinBodies.map { body in
            let tip = body.teardrop.tip
            let square = body.teardrop.square.applying(Self.scaling(about: tip, by: atEditor))
            let strips = body.area.map { PinGel.Tint.strips(along: $0, width: markStyle.pin.gelOutline / editor.zoom) } ?? []
            func judged(_ backdrop: LivePacket.Luminance?) -> PinGel.Tint {
                .pin(body.maker, resolved: body.resolved, over: square, along: strips, backdrop: backdrop, markStyle: markStyle)
            }
            var tint = judged(backdrop)
            if let edgeTurn, edgeTurn.done < 1 {
                let before = judged(edgeTurn.from).ground
                tint.ground = before + (tint.ground - before) * edgeTurn.done
            }
            var shape = PinGel.Shape.body(of: body.teardrop, tint: tint, height: 0)
            shape.rect = shape.rect.applying(Self.scaling(about: tip, by: growth).concatenating(CGAffineTransform(scaleX: editor.zoom, y: editor.zoom)))
            shape.radius = min(shape.rect.width, shape.rect.height) / 2
            shape.sharpRadius = PinGel.Shape.tip(of: shape.radius)
            let pin = markStyle.pin
            shape.height = PinHeight.marker(pin.elevation, resolved: body.resolved) * min(2 * shape.radius / max(pin.side, 1), 1)
            return shape
        }
        gel.behind = behind.behind(CGAffineTransform(scaleX: 1 / editor.zoom, y: 1 / editor.zoom))
        gel.show(shapes, within: pixels.bounds.applying(CGAffineTransform(scaleX: editor.zoom, y: editor.zoom)), moving: true)
    }

    private static func scaling(about point: CGPoint, by scale: CGFloat) -> CGAffineTransform {
        CGAffineTransform(translationX: point.x, y: point.y).scaledBy(x: scale, y: scale).translatedBy(x: -point.x, y: -point.y)
    }
}
