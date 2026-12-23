import Metal
import QuartzCore
import simd

/// Draws the sheets of deleted cards (`Peel.metal`). It holds everything a frame needs, made once, so
/// a delete's first frame costs what its others do. What a frame uses is touched only on `frames`.
final class PeelRenderer: @unchecked Sendable {
    /// Nil on a Mac without Metal, where a deleted card fades instead.
    static let shared = PeelRenderer()

    private static let samples = 4
    private static let spots = 48
    /// Each sheet's shadow is this many texels square, in a texture with this many side by side.
    private static let tileSide = 256
    private static let tileColumns = 4
    static let pixelFormat = MTLPixelFormat.bgra8Unorm

    /// The sheets' shadows side by side: added up in `shadows`, blurred across into `half` and back down.
    private struct Tiles {
        let rows: Int
        let shadows: MTLTexture
        let half: MTLTexture
        let depth: MTLTexture
    }

    /// The multisampled picture and depth a drawing resolves from, kept while its size holds.
    private struct Targets {
        let colour: MTLTexture
        let depth: MTLTexture
    }

    let device: MTLDevice
    let queue: MTLCommandQueue
    /// Frames are drawn here one after another, so a wait for the display never holds the main thread.
    /// The layer hands out its drawables autoreleased, and has only a few, so each frame lets go of its own.
    let frames = DispatchQueue(label: "\(Identity.bundleID).peel.frames", qos: .userInteractive, autoreleaseFrequency: .workItem)
    private let front: MTLRenderPipelineState
    private let back: MTLRenderPipelineState
    private let edge: MTLRenderPipelineState
    private let line: MTLRenderPipelineState
    private let rim: MTLRenderPipelineState
    private let shade: MTLRenderPipelineState
    private let flap: MTLRenderPipelineState
    private let blur: MTLRenderPipelineState
    private let cast: MTLRenderPipelineState
    private let nearest: MTLDepthStencilState
    private let anyDepth: MTLDepthStencilState
    private let light: MTLBuffer
    private let sheetIndices: MTLBuffer
    private let shadowIndices: MTLBuffer
    private let sheetIndexCount: Int
    private let shadowIndexCount: Int
    private let memoryless: Bool
    private var tiles: Tiles?
    private var targets: [SIMD2<Int>: Targets] = [:]

    init?() {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue(),
              let library = try? device.makeDefaultLibrary(bundle: Bundle(for: PeelRenderer.self)) else { return nil }
        func pipeline(_ vertex: String, _ fragment: String, tile: Bool, depth: Bool = true) -> MTLRenderPipelineState? {
            let descriptor = MTLRenderPipelineDescriptor()
            descriptor.vertexFunction = library.makeFunction(name: vertex)
            descriptor.fragmentFunction = library.makeFunction(name: fragment)
            descriptor.rasterSampleCount = tile ? 1 : Self.samples
            if depth { descriptor.depthAttachmentPixelFormat = .depth32Float }
            guard let colour = descriptor.colorAttachments[0] else { return nil }
            colour.pixelFormat = tile ? .rg16Float : Self.pixelFormat
            colour.isBlendingEnabled = depth
            colour.sourceRGBBlendFactor = .one
            colour.sourceAlphaBlendFactor = .one
            colour.destinationRGBBlendFactor = tile ? .one : .oneMinusSourceAlpha
            colour.destinationAlphaBlendFactor = tile ? .one : .oneMinusSourceAlpha
            return try? device.makeRenderPipelineState(descriptor: descriptor)
        }
        func depth(_ compare: MTLCompareFunction, writes: Bool) -> MTLDepthStencilState? {
            let descriptor = MTLDepthStencilDescriptor()
            descriptor.depthCompareFunction = compare
            descriptor.isDepthWriteEnabled = writes
            return device.makeDepthStencilState(descriptor: descriptor)
        }
        let spots = (0..<Self.spots).map { index -> SIMD2<Float> in
            let radius = (-2 * log(1 - (Double(index) + 0.5) / Double(Self.spots))).squareRoot(), angle = Double(index) * 2.39996323
            return SIMD2(Float(radius * cos(angle)), Float(radius * sin(angle)))
        }
        let sheetIndices = PeelMesh.Grid.sheet.indices, shadowIndices = PeelMesh.Grid.shadow.indices
        func buffer<T>(_ values: [T]) -> MTLBuffer? {
            device.makeBuffer(bytes: values, length: values.count * MemoryLayout<T>.stride, options: .storageModeShared)
        }
        guard let front = pipeline("peelFrontVertex", "peelFrontFragment", tile: false),
              let back = pipeline("peelBackVertex", "peelBackFragment", tile: false),
              let edge = pipeline("peelEdgeVertex", "peelEdgeFragment", tile: false),
              let line = pipeline("peelLineVertex", "peelLineFragment", tile: false),
              let rim = pipeline("peelRimVertex", "peelRimFragment", tile: false),
              let shade = pipeline("peelShadeVertex", "peelShadeFragment", tile: true),
              let flap = pipeline("peelFlapVertex", "peelFlapFragment", tile: true),
              let blur = pipeline("peelBlurVertex", "peelBlurFragment", tile: true, depth: false),
              let cast = pipeline("peelCastVertex", "peelCastFragment", tile: false),
              let nearest = depth(.less, writes: true), let anyDepth = depth(.always, writes: false),
              let light = buffer(spots), let sheetBuffer = buffer(sheetIndices), let shadowBuffer = buffer(shadowIndices) else { return nil }
        self.device = device
        self.queue = queue
        self.front = front
        self.back = back
        self.edge = edge
        self.line = line
        self.rim = rim
        self.shade = shade
        self.flap = flap
        self.blur = blur
        self.cast = cast
        self.nearest = nearest
        self.anyDepth = anyDepth
        self.light = light
        self.sheetIndices = sheetBuffer
        self.shadowIndices = shadowBuffer
        sheetIndexCount = sheetIndices.count
        shadowIndexCount = shadowIndices.count
        memoryless = device.supportsFamily(.apple2)
    }

    // MARK: What a sheet is made of

    /// The card's picture as a texture, from any thread. The GPU makes its smaller sizes before it draws
    /// a later frame.
    func texture(of bitmap: PeelPicture.Bitmap) -> MTLTexture? {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: Self.pixelFormat, width: bitmap.width,
                                                                  height: bitmap.height, mipmapped: true)
        descriptor.usage = .shaderRead
        guard let texture = device.makeTexture(descriptor: descriptor) else { return nil }
        texture.replace(region: MTLRegionMake2D(0, 0, bitmap.width, bitmap.height), mipmapLevel: 0,
                        withBytes: bitmap.data, bytesPerRow: bitmap.bytesPerRow)
        if texture.mipmapLevelCount > 1, let commands = queue.makeCommandBuffer(), let blit = commands.makeBlitCommandEncoder() {
            blit.generateMipmaps(for: texture)
            blit.endEncoding()
            commands.commit()
        }
        return texture
    }

    private func depthTexture(width: Int, height: Int, samples: Int) -> MTLTexture? {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .depth32Float, width: width, height: height, mipmapped: false)
        descriptor.usage = .renderTarget
        descriptor.storageMode = memoryless ? .memoryless : .private
        if samples > 1 {
            descriptor.textureType = .type2DMultisample
            descriptor.sampleCount = samples
        }
        return device.makeTexture(descriptor: descriptor)
    }

    /// Makes the shadow textures `count` sheets need, so a delete finds them.
    func prepare(sheets count: Int) { _ = tiles(for: count) }

    private func tiles(for count: Int) -> Tiles? {
        let rows = max(1, (count + Self.tileColumns - 1) / Self.tileColumns)
        if let tiles, tiles.rows >= rows { return tiles }
        let width = Self.tileSide * Self.tileColumns, height = Self.tileSide * rows
        func texture() -> MTLTexture? {
            let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rg16Float, width: width, height: height, mipmapped: false)
            descriptor.usage = [.renderTarget, .shaderRead]
            descriptor.storageMode = .private
            return device.makeTexture(descriptor: descriptor)
        }
        guard let shadows = texture(), let half = texture(), let depth = depthTexture(width: width, height: height, samples: 1) else { return nil }
        tiles = Tiles(rows: rows, shadows: shadows, half: half, depth: depth)
        return tiles
    }

    /// Lets the drawing memory go, once no sheet is in the air. The pipelines stay.
    func releaseMemory() {
        tiles = nil
        targets = [:]
    }

    private func targets(width: Int, height: Int) -> Targets? {
        let size = SIMD2(width, height)
        if let kept = targets[size] { return kept }
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: Self.pixelFormat, width: width, height: height, mipmapped: false)
        descriptor.textureType = .type2DMultisample
        descriptor.sampleCount = Self.samples
        descriptor.usage = .renderTarget
        descriptor.storageMode = memoryless ? .memoryless : .private
        guard let colour = device.makeTexture(descriptor: descriptor),
              let depth = depthTexture(width: width, height: height, samples: Self.samples) else { return nil }
        // Two surfaces draw at once (`PeelStage`); an older size is not drawn again.
        if targets.count > 1 { targets = [:] }
        let made = Targets(colour: colour, depth: depth)
        targets[size] = made
        return made
    }

    // MARK: A frame

    /// Draws `sheets`, from the lowest to the highest, into `texture`, which shows `area` of the screen.
    func draw(_ sheets: [PeelDrawing], surround: PeelSurround, area: CGRect, into texture: MTLTexture, with commands: MTLCommandBuffer) {
        guard let tiles = tiles(for: sheets.count), let targets = targets(width: texture.width, height: texture.height) else { return }
        var uniforms = sheets.map { PeelUniforms($0, surround: surround, area: area) }
        for index in uniforms.indices { place(&uniforms[index], at: index, in: tiles) }
        shade(sheets, &uniforms, in: tiles, with: commands)

        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = targets.colour
        pass.colorAttachments[0].resolveTexture = texture
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        pass.colorAttachments[0].storeAction = .multisampleResolve
        pass.depthAttachment.texture = targets.depth
        pass.depthAttachment.loadAction = .clear
        pass.depthAttachment.clearDepth = 1
        pass.depthAttachment.storeAction = .dontCare
        guard let encoder = commands.makeRenderCommandEncoder(descriptor: pass) else { return }
        encoder.setFrontFacing(.counterClockwise)
        encoder.setFragmentTexture(tiles.shadows, index: 1)
        let count = Double(sheets.count)
        for (index, sheet) in sheets.enumerated() {
            let length = MemoryLayout<PeelUniforms>.stride
            encoder.setVertexBytes(&uniforms[index], length: length, index: 1)
            encoder.setFragmentBytes(&uniforms[index], length: length, index: 1)
            encoder.setFragmentTexture(sheet.picture, index: 0)
            // Each sheet has its own part of the depth, so a higher one is drawn whole over a lower one.
            encoder.setViewport(MTLViewport(originX: 0, originY: 0, width: Double(texture.width), height: Double(texture.height),
                                            znear: 1 - Double(index + 1) / count, zfar: 1 - Double(index) / count))
            if sheet.castsShadow {
                encoder.setRenderPipelineState(cast)
                encoder.setDepthStencilState(anyDepth)
                encoder.setCullMode(.none)
                encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
            }
            encoder.setDepthStencilState(nearest)
            encoder.setVertexBuffer(sheet.mesh.sheet, offset: 0, index: 0)
            for (pipeline, cull) in [(front, MTLCullMode.back), (back, .front)] {
                encoder.setRenderPipelineState(pipeline)
                encoder.setCullMode(cull)
                encoder.drawIndexedPrimitives(type: .triangle, indexCount: sheetIndexCount, indexType: .uint16,
                                              indexBuffer: sheetIndices, indexBufferOffset: 0)
            }
            encoder.setCullMode(.none)
            encoder.setVertexBuffer(sheet.mesh.edge, offset: 0, index: 0)
            encoder.setRenderPipelineState(edge)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: sheet.mesh.edgeCount)
            encoder.setRenderPipelineState(rim)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: sheet.mesh.edgeCount)
            encoder.setRenderPipelineState(line)
            encoder.setDepthBias(-4, slopeScale: -2, clamp: 0)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: sheet.mesh.edgeCount)
            encoder.setDepthBias(0, slopeScale: 0, clamp: 0)
        }
        encoder.endEncoding()
    }

    private static func origin(_ index: Int) -> (x: Int, y: Int) { (index % tileColumns * tileSide, index / tileColumns * tileSide) }

    private func place(_ uniforms: inout PeelUniforms, at index: Int, in tiles: Tiles) {
        let origin = Self.origin(index), width = Float(tiles.shadows.width), height = Float(tiles.shadows.height), side = Float(Self.tileSide)
        uniforms.slot = SIMD4(Float(origin.x) / width, Float(origin.y) / height, side / width, side / height)
        uniforms.texel = 0.5 / side
    }

    /// Adds up each sheet's shadows in its place in `tiles`, and blurs them.
    private func shade(_ sheets: [PeelDrawing], _ uniforms: inout [PeelUniforms], in tiles: Tiles, with commands: MTLCommandBuffer) {
        let shaded = sheets.indices.filter { sheets[$0].castsShadow || sheets[$0].touching }
        guard !shaded.isEmpty else { return }
        let length = MemoryLayout<PeelUniforms>.stride, side = Self.tileSide
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = tiles.shadows
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        pass.depthAttachment.texture = tiles.depth
        pass.depthAttachment.loadAction = .clear
        pass.depthAttachment.clearDepth = 1
        pass.depthAttachment.storeAction = .dontCare
        guard let encoder = commands.makeRenderCommandEncoder(descriptor: pass) else { return }
        encoder.setDepthStencilState(nearest)
        encoder.setVertexBuffer(light, offset: 0, index: 2)
        for index in shaded {
            let sheet = sheets[index], origin = Self.origin(index)
            encoder.setVertexBuffer(sheet.mesh.shadow, offset: 0, index: 0)
            encoder.setVertexBytes(&uniforms[index], length: length, index: 1)
            encoder.setScissorRect(MTLScissorRect(x: origin.x, y: origin.y, width: side, height: side))
            // The curl's own shadow takes the nearer half of the depth, so the first does not hide it.
            for (pipeline, near, draws) in [(shade, 0.5, sheet.castsShadow), (flap, 0, sheet.touching)] where draws {
                encoder.setRenderPipelineState(pipeline)
                encoder.setViewport(MTLViewport(originX: Double(origin.x), originY: Double(origin.y), width: Double(side), height: Double(side),
                                                znear: near, zfar: near + 0.5))
                encoder.drawIndexedPrimitives(type: .triangle, indexCount: shadowIndexCount, indexType: .uint16,
                                              indexBuffer: shadowIndices, indexBufferOffset: 0, instanceCount: Self.spots)
            }
        }
        encoder.endEncoding()
        for (from, to, along) in [(tiles.shadows, tiles.half, SIMD2<Float>(1, 0)), (tiles.half, tiles.shadows, SIMD2<Float>(0, 1))] {
            let pass = MTLRenderPassDescriptor()
            pass.colorAttachments[0].texture = to
            pass.colorAttachments[0].loadAction = .dontCare
            pass.colorAttachments[0].storeAction = .store
            guard let encoder = commands.makeRenderCommandEncoder(descriptor: pass) else { return }
            var along = along
            encoder.setRenderPipelineState(blur)
            encoder.setFragmentTexture(from, index: 1)
            encoder.setFragmentBytes(&along, length: MemoryLayout<SIMD2<Float>>.stride, index: 2)
            for index in shaded {
                encoder.setVertexBytes(&uniforms[index], length: length, index: 1)
                encoder.setFragmentBytes(&uniforms[index], length: length, index: 1)
                encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
            }
            encoder.endEncoding()
        }
    }
}
