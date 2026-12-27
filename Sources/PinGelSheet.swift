import AppKit
import IOSurface
import Metal

/// One sheet of a gel's pieces: an IOSurface on show, and more to draw the next into.
@MainActor
final class GelSheet {
    struct Picture {
        let surface: IOSurface
        let texture: MTLTexture
    }

    /// The most pictures a draw on the clock makes: the one on show, one just replaced, one the window server is
    /// still reading, and one to draw into. A pan can draw twice in one refresh of the display.
    private static let most = 4
    /// The most that a draw which must reach the screen with something else makes, while the window server is
    /// behind. `dropSpares` lets them go.
    private static let mostInStep = 8

    /// The room in its pictures, px, and what its pieces take of it.
    private(set) var size = CGSize.zero
    private(set) var needed = CGSize.zero
    private var pictures: [Picture] = []
    private(set) var shown: Picture?
    private(set) var next: Picture?
    private var replaced: (surface: IOSurface, at: CFTimeInterval)?

    /// Makes room for `needed` px. When its pictures are too small, the next have room for `atLeast`, and half as
    /// much again up to `upTo` where they were too small, so pins coming into view one by one seldom make a picture.
    func fit(_ needed: CGSize, atLeast: CGSize, upTo: CGSize = CGSize(width: CGFloat.infinity, height: CGFloat.infinity)) {
        guard needed.width > 0, needed.height > 0 else { return empty() }
        self.needed = needed
        guard needed.width > size.width || needed.height > size.height else { return }
        func room(_ needed: CGFloat, _ had: CGFloat, _ atLeast: CGFloat, _ upTo: CGFloat) -> CGFloat {
            max(needed, atLeast, needed > had ? min(had * 1.5, upTo) : had)
        }
        size = Self.room(for: needed, CGSize(width: room(needed.width, size.width, atLeast.width, upTo.width),
                                            height: room(needed.height, size.height, atLeast.height, upTo.height)))
        pictures = []
        next = nil
    }

    func empty() {
        (pictures, shown, next, replaced) = ([], nil, nil, nil)
        (size, needed) = (.zero, .zero)
    }

    private static func room(for needed: CGSize, _ atLeast: CGSize) -> CGSize {
        CGSize(width: (max(needed.width, atLeast.width) / 16).rounded(.up) * 16, height: (max(needed.height, atLeast.height) / 16).rounded(.up) * 16)
    }

    /// Finds a picture nothing is showing to draw into, or makes one. False when all are in use. `inStep` says the
    /// draw must reach the screen with something else, such as a zoom's step.
    func prepare(_ device: MTLDevice, inStep: Bool) -> Bool {
        // One replaced in this turn of the run loop may be on its way to the window server, not yet in use there.
        let sent = replaced.flatMap { CACurrentMediaTime() - $0.at < 0.004 ? $0.surface : nil }
        next = pictures.first { $0.surface !== shown?.surface && $0.surface !== sent && !$0.surface.isInUse }
        if next == nil, pictures.count < (inStep ? Self.mostInStep : Self.most), let made = Self.picture(size, device: device) {
            pictures.append(made)
            next = made
        }
        return next != nil
    }

    /// How many pictures drawings one after another take while the window server keeps up: the one on show, the one
    /// it replaced, and one to draw into.
    private static let running = 3

    /// Makes one of the pictures a run of drawings needs, ahead of the first. False when it has them all.
    func makeSpare(_ device: MTLDevice) -> Bool {
        guard size != .zero, pictures.count < Self.running, let made = Self.picture(size, device: device) else { return false }
        pictures.append(made)
        return true
    }

    func present() {
        if let next {
            replaced = shown.map { ($0.surface, CACurrentMediaTime()) }
            shown = next
        }
        next = nil
    }

    func dropSpares() {
        pictures.removeAll { $0.surface !== shown?.surface }
        replaced = nil
    }

    /// Whether the pictures have much more room than the pieces need. If so the next drawing takes a smaller one.
    func shrink() -> Bool {
        guard size.width > needed.width * 1.2 + 64 || size.height > needed.height * 1.2 + 64 else { return false }
        size = Self.room(for: needed, .zero)
        pictures = []
        return true
    }

    /// Says the picture is sRGB by its primaries and its transfer function. Core Animation decodes a colour
    /// space set on the surface itself again for every layer in every frame, a third of what showing the
    /// pieces cost.
    private static func tagAsSRGB(_ surface: IOSurface) {
        var made: Unmanaged<CVPixelBuffer>?
        CVPixelBufferCreateWithIOSurface(nil, surface, nil, &made)
        guard let buffer = made?.takeRetainedValue() else { return }
        CVBufferSetAttachment(buffer, kCVImageBufferColorPrimariesKey, kCVImageBufferColorPrimaries_ITU_R_709_2, .shouldPropagate)
        CVBufferSetAttachment(buffer, kCVImageBufferTransferFunctionKey, kCVImageBufferTransferFunction_sRGB, .shouldPropagate)
    }

    private static func picture(_ size: CGSize, device: MTLDevice) -> Picture? {
        let width = Int(size.width), height = Int(size.height)
        guard let surface = IOSurface(properties: [.width: width, .height: height, .bytesPerElement: 4, .pixelFormat: 0x4247_5241]) else { return nil }  // BGRA
        tagAsSRGB(surface)
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false)
        descriptor.usage = .renderTarget
        descriptor.storageMode = device.hasUnifiedMemory ? .shared : .managed
        guard let texture = device.makeTexture(descriptor: descriptor, iosurface: surface, plane: 0) else { return nil }
        return Picture(surface: surface, texture: texture)
    }
}
