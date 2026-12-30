import AppKit
import ScreenCaptureKit

/// The picture of the setup window that the intro flies into the icon.
extension MenuBarIntro {
    /// The window as the window server draws it. In dark mode that has what the window's own views
    /// lack, the wallpaper's tint in the background, so a picture of the views alone looks flat beside
    /// the window it replaces. From macOS 14.4 ScreenCaptureKit captures an app's own windows without
    /// Screen Recording permission. Earlier, or when the capture fails or takes longer than a quarter
    /// second, the views are drawn instead.
    static func picture(of window: NSWindow, _ done: @escaping (NSImage?) -> Void) {
        guard #available(macOS 14.4, *) else { return done(viewsPicture(of: window)) }
        let id = CGWindowID(window.windowNumber), size = window.frame.size, scale = window.backingScaleFactor
        // The capture holds the screen's own pixel values but is labelled sRGB, so on a Display P3
        // screen every saturated colour shifted at the handover (measured on macOS 15). Labelled
        // with the screen's space, the values are shown as they were.
        let space = window.screen?.colorSpace?.cgColorSpace
        Task { @MainActor in
            let image = await WindowCapture.image(of: id, size: size, scale: scale, within: .milliseconds(250))
                .map { image in space.flatMap { image.copy(colorSpace: $0) } ?? image }
            done(image.map { NSImage(cgImage: $0, size: size) } ?? viewsPicture(of: window))
        }
    }

    /// The window's frame view drawn into a bitmap: its content and title bar, without what the
    /// window server adds.
    private static func viewsPicture(of window: NSWindow) -> NSImage? {
        guard let view = window.contentView?.superview,
              let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return nil }
        view.cacheDisplay(in: view.bounds, to: rep)
        let image = NSImage(size: view.bounds.size)
        image.addRepresentation(rep)
        return image
    }

    /// The picture on the window's own background, with what the window server adds to a window and
    /// a capture of it leaves out: its shadow, a hairline outline, and in dark mode a light rim
    /// inside the edge. The outer layer casts the shadow and the inner one clips, since a layer that
    /// clips its contents clips its shadow too.
    static func cardLayer(_ picture: NSImage, frame: NSRect, scale: CGFloat, appearance: NSAppearance) -> CALayer {
        let radius = windowCornerRadius
        let card = CALayer()
        card.frame = frame
        // Matched to an active window's on macOS 15 by how much each darkens what is behind it,
        // beside and below the window: dark and long below it, short at its sides, almost none above.
        card.shadowColor = NSColor.black.cgColor
        card.shadowOpacity = 0.75
        card.shadowRadius = 22
        card.shadowOffset = CGSize(width: 0, height: -15)
        card.shadowPath = CGPath(roundedRect: CGRect(origin: .zero, size: frame.size), cornerWidth: radius, cornerHeight: radius, transform: nil)
        let face = CALayer()
        face.name = "face"
        face.frame = card.bounds
        face.cornerRadius = radius
        face.masksToBounds = true
        appearance.performAsCurrentDrawingAppearance { face.backgroundColor = NSColor.windowBackgroundColor.cgColor }
        // A bitmap rather than the NSImage, so `render(in:)` draws it too (`flattened`).
        face.contents = picture.cgImage(forProposedRect: nil, context: nil, hints: nil) ?? picture
        face.contentsScale = scale
        face.contentsGravity = .resize
        card.addSublayer(face)
        // Measured on macOS 15 in dark mode: a black device pixel just outside the edge, and a
        // point of white at about a fifth inside it. The light-mode outline is not measured.
        let dark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let pixel = 1 / scale
        let outline = CALayer()
        outline.name = "outline"
        outline.frame = card.bounds.insetBy(dx: -pixel, dy: -pixel)
        outline.cornerRadius = radius + pixel
        outline.borderWidth = pixel
        outline.borderColor = NSColor.black.withAlphaComponent(dark ? 1 : 0.2).cgColor
        card.addSublayer(outline)
        if dark {
            let rim = CALayer()
            rim.name = "rim"
            rim.frame = card.bounds
            rim.cornerRadius = radius
            rim.borderWidth = 1
            rim.borderColor = NSColor.white.withAlphaComponent(0.19).cgColor
            card.addSublayer(rim)
        }
        return card
    }

    /// The picture the intro would fly for `window`, as the funnel draws it: the card without its
    /// shadow, with `margin` points around it. For the Intro Lab's preview.
    static func funnelPicture(of window: NSWindow, _ done: @escaping ((image: CGImage, margin: CGFloat)?) -> Void) {
        picture(of: window) { picture in
            guard let picture else { return done(nil) }
            let layer = cardLayer(picture, frame: NSRect(origin: .zero, size: window.frame.size),
                                  scale: window.backingScaleFactor, appearance: window.effectiveAppearance)
            done(flattened(layer, scale: window.backingScaleFactor, space: window.screen?.colorSpace?.cgColorSpace))
        }
    }

    /// The card without its shadow drawn into one bitmap, with `margin` points around it for the
    /// outline, which sits outside the card's edge.
    static func flattened(_ card: CALayer, scale: CGFloat, space: CGColorSpace?) -> (image: CGImage, margin: CGFloat)? {
        let margin: CGFloat = 1
        let size = card.bounds.insetBy(dx: -margin, dy: -margin).size
        guard let space = space ?? CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: Int((size.width * scale).rounded(.up)), height: Int((size.height * scale).rounded(.up)),
                                      bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.scaleBy(x: scale, y: scale)
        context.translateBy(x: margin, y: margin)
        let shadow = card.shadowOpacity
        card.shadowOpacity = 0
        card.render(in: context)
        card.shadowOpacity = shadow
        return context.makeImage().map { ($0, margin) }
    }

    /// A titled window's corner radius, which AppKit does not publish. Only the first frames show
    /// it, over the window it matches.
    static var windowCornerRadius: CGFloat {
        if #available(macOS 26, *) { return 16 }
        return 10
    }
}

@available(macOS 14.4, *)
private enum WindowCapture {
    /// The window with id `id`, at `scale`, or nil when the capture fails or has not answered
    /// within `limit`.
    static func image(of id: CGWindowID, size: CGSize, scale: CGFloat, within limit: Duration) async -> CGImage? {
        await withCheckedContinuation { continuation in
            let gate = Gate(continuation)
            Task { gate.open(with: try? await capture(id, size: size, scale: scale)) }
            Task {
                try? await Task.sleep(for: limit)
                gate.open(with: nil)
            }
        }
    }

    private static func capture(_ id: CGWindowID, size: CGSize, scale: CGFloat) async throws -> CGImage? {
        guard let window = try await SCShareableContent.currentProcess.windows.first(where: { $0.windowID == id }) else { return nil }
        let configuration = SCStreamConfiguration()
        configuration.width = Int(size.width * scale)
        configuration.height = Int(size.height * scale)
        configuration.ignoreShadowsSingleWindow = true
        configuration.showsCursor = false
        return try await SCScreenshotManager.captureImage(contentFilter: SCContentFilter(desktopIndependentWindow: window),
                                                          configuration: configuration)
    }

    /// Resumes the continuation with the first answer, the capture's or the time limit's.
    private final class Gate: @unchecked Sendable {
        private let lock = NSLock()
        private var continuation: CheckedContinuation<CGImage?, Never>?

        init(_ continuation: CheckedContinuation<CGImage?, Never>) { self.continuation = continuation }

        func open(with image: CGImage?) {
            lock.lock()
            let waiting = continuation
            continuation = nil
            lock.unlock()
            waiting?.resume(returning: image)
        }
    }
}
