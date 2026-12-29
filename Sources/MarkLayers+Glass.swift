import AppKit
import QuartzCore

/// A flight's pins between a card, which draws them flat, and the editor, which draws them in glass (`EditorPins`). A flight
/// to or from the editor holds both pictures and fades one into the other as it goes: the editor's below, with its order,
/// clusters, rings and outlines, and the card's above. The fade follows the flight's progress, so it takes as long as the
/// flight does, and a flight that turns round fades back. The glass is drawn at the editor's scale and shrinks with the
/// picture, so its sheets keep one size through the flight.
extension MarkLayers {
    /// The glass a flight takes over from: the pins last on screen, whose edges and heights it goes on from, and what the
    /// editor shows of them.
    struct GlassBefore {
        var pins: EditorPins?
        var look: EditorPins.Shown?
    }

    /// Lets everything go for `next`, the marks of the same flight turned round or made again, which start at this zoom.
    func giveWay(to next: MarkLayers?) {
        if let zoom { next?.setZoom(zoom) }
        clear()
    }

    /// Finds, among the marks this flight takes over from, the glass it goes on from.
    func goOn(from sources: [MarkLayers]) {
        func isGlassOfThese(_ source: MarkLayers) -> Bool {
            guard let drawing, let placement = source.glass?.shown?.placement else { return false }
            let ids = Set(placement.drops.map(\.id) + placement.clusters.flatMap(\.pins))
            return drawing.pins.allSatisfy { ids.contains($0.id) }
        }
        let glasses = sources.filter(isGlassOfThese)
        let editor = glasses.first { !$0.drawsPins }?.glass, flight = glasses.first(where: \.drawsPins)?.glass
        glassBefore = GlassBefore(pins: flight ?? editor, look: (editor ?? flight)?.shown)
        if let flight, let look = flight.shown, let next = glassBefore.look, !look.looksSelected(as: next) { leave(flight, look: look) }
    }

    /// A flight turned round shows its pins as the editor it goes to does now, as without a ring. The glass it had fades out over that.
    private func leave(_ glass: EditorPins, look: EditorPins.Shown) {
        let share = Tween(initial: 1) { [weak self] _ in self?.growPins() }
        glassLeaving = (glass, look, share)
        share.animate(to: 0, duration: 0.15 * Settings.shared.fadeScale) { [weak self] in
            self?.glassLeaving?.pins.layer.removeFromSuperlayer()
            self?.glassLeaving = nil
        }
    }

    /// Starts the flight's pins on their way, over `picture` if it is decoded.
    func fly(_ growth: PinGrowth, over picture: @autoclosure () -> CGImage?) {
        pinGrowth = growth
        layGlass()
        if let glass, let drawing {
            let picture = picture()
            // The editor's own, so a pin lands in the edge it flew in.
            if glass.backdrop == nil { glass.backdrop = Thumbnailer.luminance(under: drawing, in: picture) }
            glass.behind.show(picture, pixels: pixels.bounds.size)
        }
        growPins()
    }

    /// The flight's picture arrived, or a larger decode of it. Pins that already show fade to the edges it gives them. This
    /// takes only the brightness the decode kept: reading the picture here would hold up the flight.
    func takePicture(_ picture: @autoclosure () -> CGImage?) {
        guard pinGrowth != nil, let glass, let drawing else { return }
        if let arrived = Thumbnailer.luminance(under: drawing, in: nil), arrived.cells != glass.backdrop?.cells { glass.backdrop = arrived }
        glass.behind.show(picture(), pixels: pixels.bounds.size, sharper: true)
        growPins()
    }

    /// Works out what the glass shows at the editor's end, if the flight has one, and puts the glass under the flat pins.
    func layGlass() {
        guard drawsPins, let pinGrowth, let drawing, let markStyle, pinGrowth.editor.zoom > 0 else { return }
        let zoom = pinGrowth.editor.zoom, look = glassBefore.look
        guard !drawing.pins.isEmpty || look?.offer != nil else { return }
        let outlined = Set(look?.outlined.map(\.id) ?? [])
        glassAtEditor = EditorPins.Shown(
            placement: PinPlacement(drawing, side: markStyle.pin.side / zoom, edge: markStyle.edgeWidth * drawing.pointScale,
                                    apart: look?.placement.front ?? [], style: markStyle.pin),
            outlined: drawing.pins.filter { outlined.contains($0.id) }, selected: look?.selected ?? [], handles: look?.handles ?? [],
            markStyle: markStyle, transform: CGAffineTransform(scaleX: zoom, y: zoom), offer: look?.offer, raised: look?.raised ?? [])
        if let glassAtEditor { findJoining(in: glassAtEditor.placement, before: glassLeaving?.look.placement) }
        let glass = self.glass ?? makeGlass()
        glass.scalesMarkers = changesPinSize
        glass.within = pixels.bounds.applying(CGAffineTransform(scaleX: zoom, y: zoom))
        glass.layer.setAffineTransform(CGAffineTransform(scaleX: 1 / zoom, y: 1 / zoom))
        if glass.layer.superlayer !== layer { layer.insertSublayer(glass.layer, below: flatPins) }
        if let leaving = glassLeaving?.pins, leaving.layer.superlayer !== layer { layer.insertSublayer(leaving.layer, below: flatPins) }
    }

    private func makeGlass() -> EditorPins {
        let glass = EditorPins()
        glass.setScale(contentsScale)
        glass.host = host
        glass.fadesFirstEdges = true
        if let before = glassBefore.pins { glass.goOn(from: before) }
        glassBefore.pins = nil
        self.glass = glass
        return glass
    }

    /// How much of the glass shows when the flight is `share` of the way to the editor. It shows only while those that join are
    /// all but in their places (`joined`), since they leave a joined marker's edge bare beside them. It is nearly whole before
    /// the flat pins over it let anything through, so a pin is hardly ever see-through.
    static func glassOpacity(_ share: CGFloat) -> CGFloat { min(max((share - 0.25) / 0.18, 0), 1) }

    /// How much of the flat pins shows when the flight is `share` of the way to the editor. They hide what is under them
    /// until those that join have reached their places (`joined`), and then go soon, so the joined label is soon clear.
    static func flatOpacity(_ share: CGFloat) -> CGFloat { min(max((0.65 - share) / 0.3, 0), 1) }

    /// Shows the flight's pins as they are at its zoom, `growth` times the size a card draws them.
    func showGlass(growth: CGFloat) {
        guard let pinGrowth, let glass, let zoom, var shown = glassAtEditor else { return }
        let share = pinGrowth.towardEditor(atZoom: zoom)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        flatPins.opacity = Float(Self.flatOpacity(share))
        glass.layer.opacity = Float(Self.glassOpacity(share))
        glass.layer.isHidden = glass.layer.opacity <= 0
        glassLeaving?.pins.layer.opacity = glass.layer.opacity * Float(glassLeaving?.share.value ?? 0)
        shown.size = growth / growthAtEditor
        join(share: share, size: shown.size)
        // A flight from a card lays its glass out before it moves, since that takes longer than a frame.
        guard !glass.layer.isHidden || glass.shown == nil else { return }
        glass.show(shown, over: marksUnderGlass, moving: true)
        if var leaving = glassLeaving {
            leaving.look.size = shown.size
            leaving.pins.show(leaving.look, over: marksUnderGlass, moving: true)
        }
    }

    private var growthAtEditor: CGFloat {
        max(pinGrowth.map { $0.growth(atZoom: $0.editor.zoom, pointScale: drawing?.pointScale ?? 1) } ?? 1, 0.0001)
    }

    /// Whether the pins are another size against the picture at the card's end than at the editor's.
    private var changesPinSize: Bool {
        guard let pinGrowth, let drawing else { return false }
        let card = pinGrowth.to.editor ? pinGrowth.from : pinGrowth.to
        return abs(pinGrowth.growth(atZoom: card.zoom, pointScale: drawing.pointScale) / growthAtEditor - 1) > 0.001
    }

    private var marksUnderGlass: PinBackdrop.Marks? {
        guard let drawing, let markStyle, let wholeShow, let layout = shown?.layout else { return nil }
        return PinBackdrop.Marks(marks: drawing.marks, pixels: drawing.pixels, pointScale: drawing.pointScale, style: wholeShow.style,
                                 markStyle: markStyle) { mark in
            guard case .text(let text) = mark.geometry else { return mark.shapeExtent ?? .null }
            return layout(text, mark).box
        }
    }
}
