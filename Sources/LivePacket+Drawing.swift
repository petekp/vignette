import AppKit

extension LivePacket {
    /// The capture with `pins` drawn over it, at the capture's own size.
    static func draw(_ pins: [Mark], on capture: CGImage, frame: CGRect, style: TextStyle, markStyle: MarkStyle) -> CGImage? {
        guard let context = context(showing: capture) else { return nil }
        // From here on the units are the marks' own: global top-left points.
        let scale = CGFloat(capture.width) / frame.width
        context.translateBy(x: 0, y: CGFloat(capture.height))
        context.scaleBy(x: scale, y: -scale)
        context.translateBy(x: -frame.minX, y: -frame.minY)
        drawPins(pins, in: context, frame: frame, scale: scale, style: style, markStyle: markStyle)
        return context.makeImage()
    }

    /// `capture`, of the window at `frame`, with `windows`, front to back, drawn in where they stood over it. What reaches past
    /// the window's edge is cut off. Nil with none to draw. The frames are in global top-left points.
    static func draw(_ windows: [(image: CGImage, frame: CGRect)], over capture: CGImage, frame: CGRect) -> CGImage? {
        guard !windows.isEmpty, let context = context(showing: capture) else { return nil }
        let scale = CGFloat(capture.width) / frame.width
        for (image, place) in windows.reversed() {
            context.draw(image, in: CGRect(x: (place.minX - frame.minX) * scale, y: CGFloat(capture.height) - (place.maxY - frame.minY) * scale,
                                           width: place.width * scale, height: place.height * scale))
        }
        return context.makeImage()
    }

    /// `draw(_:over:frame:)`, off the main thread.
    static func drawn(_ windows: [(image: CGImage, frame: CGRect)], over capture: CGImage, frame: CGRect) async -> CGImage? {
        await Task.detached(priority: .userInitiated) { draw(windows, over: capture, frame: frame) }.value
    }

    /// A bitmap of `capture`'s size with it drawn in.
    private static func context(showing capture: CGImage) -> CGContext? {
        let space = capture.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)!
        let context = CGContext(data: nil, width: capture.width, height: capture.height, bitsPerComponent: 8, bytesPerRow: 0,
                                space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        context?.draw(capture, in: CGRect(x: 0, y: 0, width: capture.width, height: capture.height))
        return context
    }

    /// `note`, a text in global top-left points, as a drawing of `capture` holds it: in its pixels, with
    /// sizes in points of `scale`.
    func drawingNote(_ note: Mark) -> Mark? {
        guard case .text(var text) = note.geometry else { return nil }
        text.origin = CGPoint(x: (text.origin.x - frame.minX) * scale, y: (text.origin.y - frame.minY) * scale)
        text.wrap = text.wrap.map { $0 * scale }
        return Mark(geometry: .text(text), agent: note.agent, agentName: note.agentName)
    }

    /// `image` as a PNG whose DPI says `pointScale` pixels per point, as a macOS screenshot's does,
    /// so its card and its copies show it at the window's size.
    static func screenshotPNG(_ image: CGImage, pointScale: CGFloat) -> Data? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, "public.png" as CFString, 1, nil) else { return nil }
        let dpi = 72 * pointScale
        CGImageDestinationAddImage(destination, image, [kCGImagePropertyDPIWidth: dpi, kCGImagePropertyDPIHeight: dpi] as CFDictionary)
        return CGImageDestinationFinalize(destination) ? data as Data : nil
    }

    static func png(_ image: CGImage, scale: CGFloat) -> Data? {
        var image = image
        if scale < 1 {
            let width = max(1, Int((CGFloat(image.width) * scale).rounded())), height = max(1, Int((CGFloat(image.height) * scale).rounded()))
            guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                          space: image.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)!,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
            context.interpolationQuality = .high
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            guard let scaled = context.makeImage() else { return nil }
            image = scaled
        }
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, "public.png" as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, nil)
        return CGImageDestinationFinalize(destination) ? data as Data : nil
    }

    /// The part of the window round the new ink sent at full detail: as large as a reader takes
    /// without resizing at 2x, centred on the ink and kept inside the window, in fractions of it.
    static func detailBox(around ink: [Mark], in frame: CGRect) -> CGRect? {
        let extent = ink.compactMap { $0.askedExtent() }.reduce(CGRect.null) { $0.union($1) }
        guard !extent.isNull else { return nil }
        let size = CGSize(width: min(frame.width, 784), height: min(frame.height, 560))
        var origin = CGPoint(x: extent.midX - size.width / 2, y: extent.midY - size.height / 2)
        origin.x = min(max(origin.x, frame.minX), frame.maxX - size.width)
        origin.y = min(max(origin.y, frame.minY), frame.maxY - size.height)
        return CGRect(x: (origin.x - frame.minX) / frame.width, y: (origin.y - frame.minY) / frame.height,
                      width: size.width / frame.width, height: size.height / frame.height)
    }
}
