import AppKit
import Metal

/// The screenshot as a texture for markers' glass to bend (`PinBackdrop`). The flight into the editor and the editor show one
/// picture, so they share one texture, which goes once neither holds it.
@MainActor
enum PinPicture {
    private static weak var image: CGImage?
    private static weak var texture: MTLTexture?
    /// A texture on its way, and who waits for it.
    private final class Request {
        let image: CGImage
        var done: [(MTLTexture?) -> Void]

        init(_ image: CGImage, _ done: @escaping (MTLTexture?) -> Void) { (self.image, self.done) = (image, [done]) }
    }

    private static var latest: Request?

    /// What passes a picture between the main thread and the queue that makes its texture.
    private struct Passed<Value>: @unchecked Sendable { let value: Value }

    /// The texture of `image`, if one is held.
    static func made(of image: CGImage) -> MTLTexture? { image === self.image ? texture : nil }

    /// Makes the texture of `image` off the main thread, once for all who ask meanwhile.
    static func make(of image: CGImage, _ done: @escaping (MTLTexture?) -> Void) {
        if let latest, latest.image === image {
            latest.done.append(done)
            return
        }
        let request = Request(image, done)
        latest = request
        let passed = Passed(value: image), asked = Passed(value: request)
        DispatchQueue.global(qos: .userInitiated).async {
            let made = Passed(value: draw(width: passed.value.width, height: passed.value.height) { context in
                context.setBlendMode(.copy)
                context.interpolationQuality = .none
                context.draw(passed.value, in: CGRect(x: 0, y: 0, width: passed.value.width, height: passed.value.height))
            })
            DispatchQueue.main.async {
                MainActor.assumeIsolated { arrived(made.value, for: asked.value) }
            }
        }
    }

    private static func arrived(_ texture: MTLTexture?, for request: Request) {
        let image = request.image
        if texture == nil { Log.write("[gel] error backdrop \(image.width)x\(image.height) got no texture") }
        (self.image, self.texture) = (image, texture)
        if latest === request { latest = nil }
        for done in request.done { done(texture) }
    }

    /// A texture in sRGB with smaller copies of itself, which the glass reads for its blur. It is ready for any command
    /// buffer committed to the gel's queue after this returns.
    nonisolated static func draw(width: Int, height: Int, _ paint: (CGContext) -> Void) -> MTLTexture? {
        guard width > 0, height > 0, let metal = InkGel.metal, let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        let rowBytes = (width * 4 + 255) / 256 * 256
        guard let bytes = metal.device.makeBuffer(length: rowBytes * height, options: .storageModeShared),
              let context = CGContext(data: bytes.contents(), width: width, height: height, bitsPerComponent: 8, bytesPerRow: rowBytes, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
        paint(context)
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: true)
        descriptor.storageMode = .private
        descriptor.usage = [.shaderRead, .renderTarget]
        guard let texture = metal.device.makeTexture(descriptor: descriptor), let commands = metal.queue.makeCommandBuffer(),
              let blit = commands.makeBlitCommandEncoder() else { return nil }
        blit.copy(from: bytes, sourceOffset: 0, sourceBytesPerRow: rowBytes, sourceBytesPerImage: rowBytes * height,
                  sourceSize: MTLSize(width: width, height: height, depth: 1), to: texture, destinationSlice: 0, destinationLevel: 0,
                  destinationOrigin: MTLOrigin(x: 0, y: 0, z: 0))
        if texture.mipmapLevelCount > 1 { blit.generateMipmaps(for: texture) }
        blit.endEncoding()
        commands.commit()
        return texture
    }
}
