import AppKit
import Combine
import Metal
import QuartzCore
import ScreenCaptureKit

/// Draws the person's live ink as adaptive ice (`InkGel.metal`, docs/live-ink-gel-2026-10-12.md): one
/// soft rod whose width follows the hand, its colour turning from luminous ice to deep blue with what
/// is behind it (`InkBackdrop`). A mark is laid out as capsules, one a segment of its line, and its
/// head as a rounded polygon. The field pass keeps each pixel's distance to the nearest, so the line,
/// its joins and its head are one shape, and the light pass lights that shape as one surface, with
/// its glow and its shadow (docs/live-ink-one-material-2026-10-13.md).
@MainActor
enum InkGel {
    static let metal: (device: MTLDevice, queue: MTLCommandQueue, field: MTLRenderPipelineState, nearest: MTLDepthStencilState,
                       light: MTLRenderPipelineState, pieces: MTLRenderPipelineState)? = {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue(),
              let library = try? device.makeDefaultLibrary(bundle: Bundle(for: PinGel.self)) else { return nil }
        let field = MTLRenderPipelineDescriptor()
        field.vertexFunction = library.makeFunction(name: "gelFieldVertex")
        field.fragmentFunction = library.makeFunction(name: "gelField")
        field.colorAttachments[0].pixelFormat = fieldFormat
        field.depthAttachmentPixelFormat = .depth32Float
        let light = MTLRenderPipelineDescriptor()
        light.vertexFunction = library.makeFunction(name: "gelFieldVertex")
        light.fragmentFunction = library.makeFunction(name: "gelLight")
        light.colorAttachments[0].pixelFormat = .bgra8Unorm
        let pieces = MTLRenderPipelineDescriptor()
        pieces.vertexFunction = library.makeFunction(name: "gelPieceVertex")
        pieces.fragmentFunction = library.makeFunction(name: "gelPieceLight")
        pieces.colorAttachments[0].pixelFormat = .bgra8Unorm
        let nearest = MTLDepthStencilDescriptor()
        nearest.depthCompareFunction = .less
        nearest.isDepthWriteEnabled = true
        guard let fieldState = try? device.makeRenderPipelineState(descriptor: field),
              let lightState = try? device.makeRenderPipelineState(descriptor: light),
              let pieceState = try? device.makeRenderPipelineState(descriptor: pieces),
              let depthState = device.makeDepthStencilState(descriptor: nearest) else {
            Log.write("[live-ink] error gel pipelines did not build")
            return nil
        }
        return (device, queue, fieldState, depthState, lightState, pieceState)
    }()

    /// The field's distance and half width, then a box's shimmer phase and tint or live ink's length
    /// along its line, a pixel each.
    static let fieldFormat = MTLPixelFormat.rgba16Float
    /// What the field reads where no part of the mark is near.
    static let far: Double = 10_000

    struct Uniforms {
        var size: SIMD2<Float>
        var scale: Float
        var time: Float
        var light: SIMD4<Float>
        var deep: SIMD4<Float>
        var glow: SIMD4<Float>
        var more: SIMD4<Float>
        var behind: SIMD4<Float>
        /// xy: px taken off every vertex's place, so a line laid out once can be drawn as its layer moves.
        /// zw: the layer's corner on the screen in px, which a rounded box's shimmer is measured from, so
        /// the shimmer stays put on the screen as the layer's frame steps; 0 where that place is not known.
        var offset: SIMD4<Float>
        var material: SIMD4<Float>
        var lightPlace: SIMD4<Float>
        /// The head's corners in px, two to each, moved in by its rounding.
        var head: (SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>) = (.zero, .zero, .zero, .zero)
        /// The corner count, the rounding in px, how far the head is shrunk in px, and px along the line at it.
        var headShape: SIMD4<Float> = .zero
        /// x: the line's half width where it meets the head; y: a pin's bevel. In px.
        var headMore: SIMD4<Float> = .zero
        /// The pointer's place in px of the layer, its light's height over the screen in px, and how
        /// much of the light it gives: 0 where the layer's place on the screen is not known.
        var pointer: SIMD4<Float> = .zero
        /// x: the white border outside a pin's edge, px; y: its opacity. 0 for live ink.
        var border: SIMD4<Float> = .zero
        /// The hold's light, two fills (`HoldFillBand.uniforms`): the newest, and one older still fading
        /// out under it. None with no light, as on a pin.
        var holdFill: (SIMD4<Float>, SIMD4<Float>) = (.zero, .zero)
        /// Its brightness, its glow, its front's softness in pt, and 1 when it brightens evenly.
        var holdLook: SIMD4<Float> = .zero
    }

    /// What a layer draws: its line in points of the layer, and its head's corners.
    struct Shape {
        var stroke: InkHand.Stroke
        var width: CGFloat
        var head: [CGPoint]
    }

    /// The most corners a head can have.
    static let headCorners = 8

    /// The corners of a filled head, in order.
    static func corners(of path: CGPath?) -> [CGPoint] {
        var corners: [CGPoint] = []
        path?.applyWithBlock { element in
            switch element.pointee.type {
            case .moveToPoint, .addLineToPoint: corners.append(element.pointee.points[0])
            case .addQuadCurveToPoint: corners.append(element.pointee.points[1])
            case .addCurveToPoint: corners.append(element.pointee.points[2])
            default: break
            }
        }
        if corners.count > 1, let first = corners.first, let last = corners.last, hypot(first.x - last.x, first.y - last.y) < 0.01 { corners.removeLast() }
        return Array(corners.prefix(headCorners))
    }

    /// Puts `shape`'s head into `uniforms`, laid out from `origin`: its corners moved in by its
    /// rounding, which is a share of the line's width where it meets the head so the two read as one
    /// soft shape, and shrunk toward its middle by `1 - grown` of the way, so it grows out of the line.
    static func head(of shape: Shape, origin: CGPoint, scale: CGFloat, grown: CGFloat, into uniforms: inout Uniforms) {
        let corners = shape.head
        guard corners.count > 2 else { uniforms.headShape = .zero; return }
        let lineHalf = max((shape.stroke.widths.last ?? 1) * shape.width / 2, 0.5)
        // The middle a rounding keeps its edges parallel round: a triangle's incentre, else the mean.
        var middle = CGPoint(x: corners.map(\.x).reduce(0, +) / CGFloat(corners.count), y: corners.map(\.y).reduce(0, +) / CGFloat(corners.count))
        if corners.count == 3 {
            let (a, b, c) = (corners[0], corners[1], corners[2])
            let la = hypot(b.x - c.x, b.y - c.y), lb = hypot(a.x - c.x, a.y - c.y), lc = hypot(a.x - b.x, a.y - b.y)
            let sum = max(la + lb + lc, .ulpOfOne)
            middle = CGPoint(x: (la * a.x + lb * b.x + lc * c.x) / sum, y: (la * a.y + lb * b.y + lc * c.y) / sum)
        }
        let inradius = zip(corners, corners.dropFirst() + [corners[0]]).map { a, b -> CGFloat in
            let dx = b.x - a.x, dy = b.y - a.y
            return abs((middle.x - a.x) * dy - (middle.y - a.y) * dx) / max(hypot(dx, dy), .ulpOfOne)
        }.min() ?? 0
        guard inradius > 0.1 else { uniforms.headShape = .zero; return }
        let rounding = min(lineHalf * headRounding, inradius * 0.8)
        let keep = 1 - rounding / inradius
        let px = corners.map { p -> SIMD2<Float> in
            SIMD2(Float((middle.x + (p.x - middle.x) * keep - origin.x) * scale), Float((middle.y + (p.y - middle.y) * keep - origin.y) * scale))
        }
        func pair(_ i: Int) -> SIMD4<Float> {
            SIMD4(lowHalf: i < px.count ? px[i] : .zero, highHalf: i + 1 < px.count ? px[i + 1] : .zero)
        }
        uniforms.head = (pair(0), pair(2), pair(4), pair(6))
        uniforms.headShape = SIMD4(Float(px.count), Float(rounding * scale), Float((1 - min(max(grown, 0), 1)) * inradius * scale),
                                   Float((InkHand.lengths(shape.stroke.points).last ?? 0) * scale))
        uniforms.headMore = SIMD4(Float(lineHalf * scale), 0, 0, 0)
    }

    /// How round a head's corners are, a share of the line's half width where it meets the head.
    static let headRounding: CGFloat = 0.6

    /// The tweaks' values as the shader takes them. `override` is the done state's colour, which
    /// takes the ice's place and, darkened, the deep blue's.
    static func uniforms(_ ui: UITweaks, size: CGSize, scale: CGFloat, time: CFTimeInterval, override: CGColor?,
                         deepness: CGFloat) -> Uniforms {
        let light = rgb(override ?? SRGB(hex: ui.inkGelLight)?.cgColor ?? defaultIce)
        let deep = override.map { rgb($0) * 0.45 } ?? rgb(SRGB(hex: ui.inkGelDeep)?.cgColor ?? defaultDeep)
        return Uniforms(size: SIMD2(Float(size.width), Float(size.height)), scale: Float(scale), time: Float(time),
                        light: SIMD4(light, Float(ui.inkGelCore)), deep: SIMD4(deep, 0),
                        glow: SIMD4(Float(ui.inkGelGlow), Float(ui.inkGelBloom), Float(ui.inkGelGlowRadius * scale), Float(ui.inkGelShadow)),
                        more: SIMD4(0, Float(ui.inkGelWander), Float(ui.inkGelShimmer), Float(ui.inkGelSheen)),
                        behind: SIMD4(Float(deepness), 0, 0, Float(ui.inkGelSheathDepth)), offset: .zero,
                        material: SIMD4(Float(ui.inkGelHighlightSharpness), Float(ui.inkGelGlowFalloff), Float(ui.inkGelDeepEdge), Float(ui.inkGelEdgeOpacity)),
                        lightPlace: SIMD4(Float(ui.inkGelShimmerLength), Float(ui.inkGelShimmerSpeed), Float(ui.inkGelLightAngle * .pi / 180),
                                          Float(ui.inkGelLightHeight)))
    }

    /// Encodes the field pass and the light pass of `draws`, the vertex buffers of one layer's shapes,
    /// into `commands`, drawing into `drawable`. `palette` holds a rounded box's light and deep colours
    /// in pairs (`BoxTint` in InkGelLight.h).
    static func encode(_ draws: [(buffer: MTLBuffer, start: Int, count: Int)], uniforms: Uniforms,
                       targets: (field: MTLTexture, depth: MTLTexture), into drawable: CAMetalDrawable, commands: MTLCommandBuffer,
                       palette: [SIMD4<Float>] = []) -> Bool {
        guard let metal else { return false }
        var uniforms = uniforms
        func pass(into texture: MTLTexture, clear: MTLClearColor) -> MTLRenderPassDescriptor {
            let pass = MTLRenderPassDescriptor()
            pass.colorAttachments[0].texture = texture
            pass.colorAttachments[0].loadAction = .clear
            pass.colorAttachments[0].clearColor = clear
            pass.colorAttachments[0].storeAction = .store
            return pass
        }
        let fieldPass = pass(into: targets.field, clear: MTLClearColor(red: far, green: 1, blue: 0, alpha: 0))
        fieldPass.depthAttachment.texture = targets.depth
        fieldPass.depthAttachment.loadAction = .clear
        fieldPass.depthAttachment.clearDepth = 1
        fieldPass.depthAttachment.storeAction = .dontCare
        guard let field = commands.makeRenderCommandEncoder(descriptor: fieldPass) else { return false }
        field.setRenderPipelineState(metal.field)
        field.setDepthStencilState(metal.nearest)
        field.setVertexBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 1)
        field.setFragmentBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 1)
        for draw in draws where draw.count > 0 {
            field.setVertexBuffer(draw.buffer, offset: 0, index: 0)
            field.drawPrimitives(type: .triangle, vertexStart: draw.start, vertexCount: draw.count)
        }
        field.endEncoding()

        guard let light = commands.makeRenderCommandEncoder(descriptor: pass(into: drawable.texture, clear: MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0))) else { return false }
        light.setRenderPipelineState(metal.light)
        light.setFragmentTexture(targets.field, index: 0)
        light.setVertexBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 1)
        light.setFragmentBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 1)
        light.setFragmentBytes(palette + [.zero], length: (palette.count + 1) * MemoryLayout<SIMD4<Float>>.stride, index: 2)
        for draw in draws where draw.count > 0 {
            light.setVertexBuffer(draw.buffer, offset: 0, index: 0)
            light.drawPrimitives(type: .triangle, vertexStart: draw.start, vertexCount: draw.count)
        }
        light.endEncoding()
        return true
    }

    /// The ice and the deep blue when the settings' colours do not parse.
    static let defaultIce = CGColor(srgbRed: 0.55, green: 0.78, blue: 1, alpha: 1)
    static let defaultDeep = CGColor(srgbRed: 0.14, green: 0.3, blue: 0.62, alpha: 1)

    /// How deep a stroke over content of both kinds goes: far enough that its deep sheath starts a
    /// little past the middle of the line, leaving a light middle, at `sheathDepth`.
    static func mixedDeepness(sheathDepth: Double) -> CGFloat { CGFloat(min(0.57 / max(sheathDepth, 0.01), 1)) }

    private static func rgb(_ colour: CGColor) -> SIMD3<Float> {
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        guard let c = colour.converted(to: space, intent: .defaultIntent, options: nil)?.components, c.count >= 3 else { return SIMD3(0.55, 0.78, 1) }
        return SIMD3(Float(c[0]), Float(c[1]), Float(c[2]))
    }
}

/// A line's settled start, laid out once in px and kept in a buffer that only grows, so a line under
/// the pen costs the same to lay out at every length. A frame the GPU is still drawing reads only
/// vertices that were there when it was encoded, and those are never written again.
@MainActor
final class SettledLine {
    let builder: InkGel.Builder
    /// The segments laid out, from the line's start, and the length along the line to their end.
    private(set) var segments = 0
    private(set) var length: CGFloat = 0
    private(set) var vertices = GrowingBuffer()
    /// Each segment's first vertex, and the length along the line at its start.
    private(set) var starts: [Int] = []
    private(set) var alongs: [CGFloat] = []

    init(builder: InkGel.Builder) {
        self.builder = builder
    }

    /// Lays out the segments of `stroke` that its first `settled` points fix. A segment's end is
    /// mitred to the segment after it, so the last settled point ends no segment yet.
    func extend(_ stroke: InkHand.Stroke, settled: Int, device: MTLDevice) {
        let fixed = min(settled, stroke.points.count) - 2
        guard fixed > segments else { return }
        for index in segments..<fixed {
            starts.append(vertices.vertexCount)
            alongs.append(length)
            let laid = builder.segments(stroke, index..<index + 1, startLength: length)
            vertices.append(laid.vertices, device: device)
            length = laid.endLength
        }
        segments = fixed
    }

    /// Vertices in a shared buffer that only grows: a bigger one takes a copy of what is there.
    struct GrowingBuffer {
        private(set) var buffer: MTLBuffer?
        private(set) var vertexCount = 0

        mutating func append(_ floats: [Float], device: MTLDevice) {
            guard !floats.isEmpty else { return }
            let used = vertexCount * 10 * MemoryLayout<Float>.stride, adding = floats.count * MemoryLayout<Float>.stride
            if (buffer?.length ?? 0) < used + adding {
                guard let bigger = device.makeBuffer(length: max(2 * (buffer?.length ?? 0), used + adding, 1 << 16), options: .storageModeShared) else { return }
                if let buffer, used > 0 { bigger.contents().copyMemory(from: buffer.contents(), byteCount: used) }
                buffer = bigger
            }
            guard let buffer else { return }
            floats.withUnsafeBytes { buffer.contents().advanced(by: used).copyMemory(from: $0.baseAddress!, byteCount: adding) }
            vertexCount += floats.count / 10
        }
    }
}
