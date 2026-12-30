import AppKit
import IOSurface
import Metal
import QuartzCore
import simd

/// A pin gel's picture, kept only where its light reaches: the band along an area's edge rather than the
/// whole area. It is cut into pieces that never overlap, each shown by a layer of its own and packed into
/// one of two sheets, so a redraw is one pass over each sheet and makes no texture. More pieces than
/// `mostLayers`, as many pins make, are drawn in their places on one sheet the size of the gel instead,
/// shown by one layer.
@MainActor
final class PinGelPieces {
    /// Holds the pieces' layers, in the coordinates of the gel's frame.
    let layer = CALayer()
    /// Called when a sheet has more room than its pieces need once nothing has been laid out for a while, so the
    /// gel draws them again in a smaller one.
    var shrank: (() -> Void)?
    /// Tall pieces stand side by side in one sheet and the others are stacked in the other, so neither sheet
    /// is much larger than what it holds.
    private let stacked = GelSheet(), standing = GelSheet()
    private(set) var pieces: [Piece] = []
    private(set) var pieceLayers: [CALayer] = []
    /// The markers that get a piece each (`PinGelPieces+Markers.swift`), and how many times its drawn size each is shown.
    var markers: [Marker] = [], size: CGFloat = 1
    private var vertices: MTLBuffer?, boxes: MTLBuffer?, paints: MTLBuffer?
    /// How many vertices `stacked` takes; the rest are `standing`'s.
    private var stackedVertices = 0, vertexCount = 0
    private(set) var scale: CGFloat = 2
    private var laidAt: CFTimeInterval = 0, drawnAt: CFTimeInterval = 0, sparedAt: CFTimeInterval = 0
    /// The areas' sizes as last laid out, in pt: a drag changes them, and a pin's bloom does not.
    private var areas: [SIMD2<Float>] = []
    /// Where the gel's frame was when the pieces were last shown.
    private var shownAt = CGPoint.zero
    private var willTrim = false

    /// A piece's place on the gel and on its sheet, both in px.
    struct Piece {
        let place: CGRect
        let onSheet: CGPoint
        let stands: Bool
        var marker: Int?
    }

    /// A corner of a triangle as the shader takes it (`PieceVertex`), in px, and the first and the number of
    /// the boxes whose light reaches its piece.
    private struct Corner {
        var onSheet: SIMD2<Float>, shift: SIMD2<Float>
        var near: SIMD2<UInt32>
    }

    /// The most pieces that get a layer each, unless the gel asks for more. Every layer adds to the commit that shows a drawing.
    nonisolated static let mostLayers = 12
    private let mostLayers: Int
    /// The longest a sheet's packed pieces may be, px. A sheet makes at most half as much room again, and the GPU
    /// of every Mac takes a texture of 16,384.
    static let longestSide: CGFloat = 8192

    /// A rounded box as the shader takes it (`GelBox` in InkGelPieces.metal), in px.
    struct Box {
        var centre: SIMD2<Float>, extent: SIMD2<Float>
        /// Its corners' radius, its tint's code, a rod's half width or 0, and how round its sharp corner is.
        var look: SIMD4<Float>
        /// The pixels its light reaches: `outer` but not `hole`, each its left, top, right and bottom.
        var outer: SIMD4<Float>, hole: SIMD4<Float>
        /// How it melts into the boxes before it (`GelBox.melt`), and above 0 for one flat colour.
        var melt: SIMD4<Float> = .zero
        /// A drop's stretch (`GelBox.stretch`).
        var stretch: SIMD4<Float> = .zero
        /// What its light says (`GelBox.state`).
        var state: SIMD4<Float> = SIMD4(1, 0, 0, 0)
        /// How high it is, and above 0 for one that another layer draws under this one.
        var more: SIMD2<Float> = .zero
    }

    init(mostLayers: Int) {
        self.mostLayers = mostLayers
        layer.anchorPoint = .zero
        // The pieces never overlap, so fading each is fading them all, with no picture of the group.
        layer.allowsGroupOpacity = false
    }

    /// Lays out the pieces `boxes` light, cut to `clip`. `paints` are the colours their tints name. `longest` is how large, in px, a
    /// drag can make an area.
    func lay(_ boxes: [Box], painted paints: [GlassPaint], within clip: CGRect, longest: CGSize, scale: CGFloat, device: MTLDevice) {
        self.scale = scale
        laidAt = CACurrentMediaTime()
        let pin = Settings.shared.data.ui.markStyle.pin, margins = PinGel.margins
        let own = boxes.filter { $0.more.y <= 0 }, rods = own.filter { $0.look.z > 0 }, sizes = rods.map { $0.extent * 2 / Float(scale) }
        let dragged = !areas.isEmpty && (areas.count != sizes.count || zip(areas, sizes).contains { simd_distance($0, $1) > 0.5 })
        areas = sizes
        // The width of the band along an area's edge once its pin has bloomed, with the handles it has while selected.
        let band = rods.map {
            (max(2 * CGFloat($0.look.z), pin.gelOutline * scale, pin.gelHandle * scale) + 2 * (margins.margin(at: PinHeight.outline(pin.elevation)) * scale + CGFloat($0.look.x))).rounded(.up) + 2
        }.max()
        let places = markers.isEmpty ? Self.places(own, within: clip) : []
        if !markers.isEmpty {
            let rows = markerPieces(boxes)
            pieces = rows.pieces
            stacked.fit(rows.size, atLeast: .zero)
            standing.empty()
        } else if let packed = pack(places, band: band) {
            pieces = packed.pieces
            if let band {
                // Two bands on each sheet, and room for an outline that a bloom still widens. A drag lengthens the
                // bands, so once one does, there is room for the longest, and the rest of the drag makes no picture.
                let across = 2 * (band + 2), spare = 2 * pin.gelOutline * scale
                stacked.fit(packed.stacked, atLeast: CGSize(width: dragged ? longest.width : packed.stacked.width + spare, height: across))
                standing.fit(packed.standing, atLeast: CGSize(width: across, height: dragged ? longest.height : packed.standing.height + spare))
            } else {
                // A whole teardrop, from the first step of its bloom to the top of its way up in a hand, and a few that the
                // view's edge cuts narrow.
                let highest = PinHeight.marker(pin.elevation, raised: 1, held: 1)
                let drop = (pin.side * PinHeight.size(at: highest, elevation: pin.elevation) + 2 * margins.margin(at: highest)) * scale + 4
                stacked.fit(packed.stacked, atLeast: CGSize(width: drop, height: drop))
                standing.fit(packed.standing, atLeast: CGSize(width: 4 * drop, height: drop))
            }
        } else {
            pieces = [Piece(place: clip, onSheet: CGPoint(x: 1, y: 1), stands: false)]
            stacked.fit(CGSize(width: clip.width + 2, height: clip.height + 2), atLeast: .zero, upTo: longest)
            standing.empty()
        }
        let drawn = !markers.isEmpty || pieces.count == places.count ? pieces : places.map { place in
            Piece(place: place, onSheet: CGPoint(x: place.minX - clip.minX + 1, y: place.minY - clip.minY + 1), stands: false)
        }
        cut(drawn, from: boxes, device: device)
        self.paints = paints.isEmpty ? nil : device.makeBuffer(bytes: paints, length: paints.count * MemoryLayout<GlassPaint>.stride)
    }

    /// Lays `drawn` out as triangles, each with the boxes that can light it, so a pixel costs what is near it
    /// however many pins there are.
    private func cut(_ drawn: [Piece], from boxes: [Box], device: MTLDevice) {
        var corners: [Corner] = [], near: [Box] = []
        for piece in drawn {
            // Boxes that melt together are read 2 px either side, from up to a pixel outside the piece.
            let reach = piece.place.insetBy(dx: -4, dy: -4), first = near.count
            near += (piece.marker.map { self.boxes(seenBy: $0, among: boxes) } ?? boxes).filter { Self.rect($0.outer).intersects(reach) && !Self.rect($0.hole).contains(reach) }
            let range = SIMD2(UInt32(first), UInt32(near.count - first))
            // A pixel of the picture round each piece keeps its edge right where the layer is off the pixel grid.
            let onSheet = CGRect(origin: piece.onSheet, size: piece.place.size).insetBy(dx: -1, dy: -1)
            let shift = SIMD2(Float(piece.place.minX - piece.onSheet.x), Float(piece.place.minY - piece.onSheet.y))
            for corner in [(onSheet.minX, onSheet.minY), (onSheet.maxX, onSheet.minY), (onSheet.minX, onSheet.maxY),
                           (onSheet.maxX, onSheet.minY), (onSheet.maxX, onSheet.maxY), (onSheet.minX, onSheet.maxY)] {
                corners.append(Corner(onSheet: SIMD2(Float(corner.0), Float(corner.1)), shift: shift, near: range))
            }
        }
        vertexCount = corners.count
        stackedVertices = drawn.count(where: { !$0.stands }) * 6
        vertices = corners.isEmpty ? nil : device.makeBuffer(bytes: corners, length: corners.count * MemoryLayout<Corner>.stride)
        self.boxes = near.isEmpty ? nil : device.makeBuffer(bytes: near, length: near.count * MemoryLayout<Box>.stride)
    }

    /// Packs `places` into the two sheets, with the room each takes, the stacked ones first. Nil when there are
    /// too many for a layer each or a sheet would be too long. `band` is the width of the widest area's band.
    private func pack(_ places: [CGRect], band: CGFloat?) -> (pieces: [Piece], stacked: CGSize, standing: CGSize)? {
        guard places.count <= mostLayers else { return nil }
        var heights = CGSize.zero, widths = CGSize.zero
        let pieces = places.map { place in
            // An area's sides stand however short they are, so a drag never moves them to the other sheet. A
            // whole teardrop, whose sides can round to a px more or less, is always stacked.
            let stands = place.width <= (band ?? 0) || place.height > place.width + 2
            if stands {
                defer { widths = CGSize(width: widths.width + place.width + 2, height: max(widths.height, place.height + 2)) }
                return Piece(place: place, onSheet: CGPoint(x: widths.width + 1, y: 1), stands: true)
            }
            defer { heights = CGSize(width: max(heights.width, place.width + 2), height: heights.height + place.height + 2) }
            return Piece(place: place, onSheet: CGPoint(x: 1, y: heights.height + 1), stands: false)
        }.sorted { !$0.stands && $1.stands }
        guard max(heights.height, widths.width) <= Self.longestSide else { return nil }
        return (pieces, heights, widths)
    }

    static func rect(_ sides: SIMD4<Float>) -> CGRect {
        CGRect(x: CGFloat(sides.x), y: CGFloat(sides.y), width: CGFloat(max(sides.z - sides.x, 0)), height: CGFloat(max(sides.w - sides.y, 0)))
    }

    /// The pixels of `clip` that `boxes` light, as rects that never overlap: a rod's four bands, or a box's whole rect.
    private static func places(_ boxes: [Box], within clip: CGRect) -> [CGRect] {
        // Every pixel the light may touch: the outer sides rounded out, the hole's rounded in.
        var lit = boxes.map { box in
            (outer: rect(box.outer).integral, hole: rect(SIMD4(lowHalf: box.hole.lowHalf.rounded(.up), highHalf: box.hole.highHalf.rounded(.down))))
        }
        // An area's handles reach a little past the band along its edge. The band widens to take them in, as
        // each would otherwise leave three slivers.
        for (small, box) in zip(lit, boxes) where box.look.z <= 0 {
            let centre = CGPoint(x: small.outer.midX, y: small.outer.midY)
            for i in lit.indices where !lit[i].hole.isEmpty && lit[i].outer.contains(centre) && !lit[i].hole.contains(centre) {
                lit[i].outer = lit[i].outer.union(small.outer)
                lit[i].hole = narrowed(lit[i].hole, clearOf: small.outer)
            }
        }
        return lit.reduce(into: []) { places, box in
            let outer = box.outer.intersection(clip)
            guard !outer.isEmpty else { return }
            var new = subtract(box.hole, from: outer)
            for place in places where place.intersects(outer) { new = new.flatMap { subtract(place, from: $0) } }
            places += new
        }
    }

    /// `hole` with the side `rect` crosses moved in until it no longer does.
    private static func narrowed(_ hole: CGRect, clearOf rect: CGRect) -> CGRect {
        guard hole.intersects(rect) else { return hole }
        let minX = rect.minX <= hole.minX ? min(rect.maxX, hole.maxX) : hole.minX
        let maxX = rect.maxX >= hole.maxX ? max(rect.minX, minX) : hole.maxX
        return CGRect(x: minX, y: hole.minY, width: maxX - minX, height: hole.height)
    }

    /// `rect` without `hole`: the whole width above and below it, and what is left on either side.
    private static func subtract(_ hole: CGRect, from rect: CGRect) -> [CGRect] {
        let hole = hole.intersection(rect)
        guard !hole.isEmpty else { return [rect] }
        return [CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: hole.minY - rect.minY),
                CGRect(x: rect.minX, y: hole.maxY, width: rect.width, height: rect.maxY - hole.maxY),
                CGRect(x: rect.minX, y: hole.minY, width: hole.minX - rect.minX, height: hole.height),
                CGRect(x: hole.maxX, y: hole.minY, width: rect.maxX - hole.maxX, height: hole.height)].filter { !$0.isEmpty }
    }

    /// Makes one picture of those the next drawings need, unless the sheets have them all. They are let go once it is
    /// not asked and nothing is drawn for `restDelay`.
    func makeSpare(_ device: MTLDevice) -> Bool {
        keepSpares()
        return stacked.makeSpare(device) || standing.makeSpare(device)
    }

    func keepSpares() {
        sparedAt = CACurrentMediaTime()
        trimLater()
    }

    /// Encodes a drawing of every piece into `commands`. False when a sheet has no picture to draw into.
    /// `inStep` is `GelSheet.prepare`'s.
    func encode(_ look: GlassLook, behind: PinBackdrop.Placed?, inStep: Bool, into commands: MTLCommandBuffer) -> Bool {
        guard vertexCount > 0 else { return true }
        guard let metal = InkGel.metal, let vertices, let boxes, let paints else { return false }
        let draws = [(stacked, 0, stackedVertices), (standing, stackedVertices, vertexCount - stackedVertices)].filter { $0.2 > 0 }
        guard draws.allSatisfy({ $0.0.prepare(metal.device, inStep: inStep) }) else { return false }
        var look = look, backdrop = behind?.glass ?? GlassBackdrop()
        for (sheet, first, number) in draws {
            guard let texture = sheet.next?.texture else { return false }
            let pass = MTLRenderPassDescriptor()
            pass.colorAttachments[0].texture = texture
            pass.colorAttachments[0].loadAction = .clear
            pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
            pass.colorAttachments[0].storeAction = .store
            // The spare room is neither cleared nor shown.
            (pass.renderTargetWidth, pass.renderTargetHeight) = (Int(sheet.needed.width), Int(sheet.needed.height))
            guard let encoder = commands.makeRenderCommandEncoder(descriptor: pass) else { return false }
            var size = SIMD2(Float(texture.width), Float(texture.height))
            encoder.setViewport(MTLViewport(originX: 0, originY: 0, width: Double(texture.width), height: Double(texture.height), znear: 0, zfar: 1))
            encoder.setRenderPipelineState(metal.pieces)
            encoder.setVertexBuffer(vertices, offset: 0, index: 0)
            encoder.setVertexBytes(&size, length: MemoryLayout<SIMD2<Float>>.stride, index: 1)
            encoder.setFragmentBuffer(paints, offset: 0, index: 2)
            encoder.setFragmentBuffer(boxes, offset: 0, index: 3)
            encoder.setFragmentBytes(&look, length: MemoryLayout<GlassLook>.stride, index: 4)
            encoder.setFragmentBytes(&backdrop, length: MemoryLayout<GlassBackdrop>.stride, index: 5)
            encoder.setFragmentTexture(behind?.textures.picture ?? InkGel.blank, index: 0)
            encoder.setFragmentTexture(behind?.textures.marks ?? InkGel.blank, index: 1)
            encoder.drawPrimitives(type: .triangle, vertexStart: first, vertexCount: number)
            encoder.endEncoding()
        }
        return true
    }

    /// Shows what `encode` drew, once it is scheduled. The pieces' places change with it, so none shows
    /// another drawing's part.
    func present() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        stacked.present()
        standing.present()
        while pieceLayers.count < pieces.count {
            let piece = CALayer()
            piece.anchorPoint = .zero
            piece.edgeAntialiasingMask = []
            layer.addSublayer(piece)
            pieceLayers.append(piece)
        }
        for piece in pieceLayers[pieces.count...] { piece.removeFromSuperlayer() }
        pieceLayers.removeSubrange(pieces.count...)
        for (shown, piece) in zip(pieceLayers, pieces) {
            let sheet = piece.stands ? standing : stacked
            shown.contents = sheet.shown?.surface
            let place = piece.place
            let frame = CGRect(x: place.minX / scale, y: place.minY / scale, width: place.width / scale, height: place.height / scale)
            let part = CGRect(x: piece.onSheet.x / sheet.size.width, y: piece.onSheet.y / sheet.size.height,
                              width: place.width / sheet.size.width, height: place.height / sheet.size.height)
            if let marker = piece.marker {
                show(shown, in: frame, of: markers[marker])
            } else if shown.frame != frame {
                shown.frame = frame
            }
            if shown.contentsRect != part { shown.contentsRect = part }
        }
        CATransaction.commit()
        shownAt = layer.position
        drawnAt = CACurrentMediaTime()
        trimLater()
    }

    /// Keeps the pieces where they show while the gel's frame moves, as nothing new was drawn for it.
    func stay() {
        let moved = CGPoint(x: shownAt.x - layer.position.x, y: shownAt.y - layer.position.y)
        guard moved != .zero else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for piece in pieceLayers { piece.position = CGPoint(x: piece.position.x + moved.x, y: piece.position.y + moved.y) }
        CATransaction.commit()
        shownAt = layer.position
    }

    /// Takes the gel's frame as the pieces' place, as they moved with it.
    func moveAlong() { shownAt = layer.position }

    /// Lets every picture go, as no shape shows.
    func clear() {
        pieces = []
        areas = []
        (vertices, boxes, paints) = (nil, nil, nil)
        (stackedVertices, vertexCount) = (0, 0)
        stacked.empty()
        standing.empty()
        present()
    }

    /// How long after the last drawing the pictures not on show are let go, and after the last change of
    /// shape a drag's spare room.
    private static let restDelay: CFTimeInterval = 1

    private func trimLater() {
        guard !willTrim else { return }
        willTrim = true
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.restDelay) { [weak self] in
            guard let self else { return }
            willTrim = false
            let now = CACurrentMediaTime(), rests = now - max(drawnAt, sparedAt) >= Self.restDelay
            if rests { [stacked, standing].forEach { $0.dropSpares() } }
            if now - laidAt >= Self.restDelay, [stacked, standing].map({ $0.shrink() }).contains(true) { shrank?() }
            if !rests { trimLater() }
        }
    }
}
