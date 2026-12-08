import AppKit
import ImageIO

extension Thumbnailer {
    /// The file's pixels as displayed, as PNG, whatever format it is stored in: a paste target may
    /// ignore an orientation flag, so it is applied to the pixels. Returns the bytes unchanged when
    /// the file is a PNG with no flag to apply, so the common case costs one read.
    static func png(from url: URL) -> Data? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let upright = turned(source)
        if upright == nil, CGImageSourceGetType(source) == "public.png" as CFString { return try? Data(contentsOf: url) }
        return png(of: upright ?? CGImageSourceCreateImageAtIndex(source, 0, nil))
    }

    /// The same for an image already read.
    static func png(from data: Data) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let upright = turned(source)
        if upright == nil, CGImageSourceGetType(source) == "public.png" as CFString { return data }
        return png(of: upright ?? CGImageSourceCreateImageAtIndex(source, 0, nil))
    }

    /// The image at full size as displayed, as `Stitch.decode` draws a piece, or nil when it has no
    /// orientation flag to apply.
    private static func turned(_ source: CGImageSource) -> CGImage? {
        guard let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              properties[kCGImagePropertyOrientation] as? Int ?? 1 != 1,
              let pixels = PixelSize(imageProperties: properties) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: max(pixels.width, pixels.height),
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    private static func png(of image: CGImage?) -> Data? {
        guard let cg = image else { return nil }
        let out = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(out, "public.png" as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, cg, nil)
        return CGImageDestinationFinalize(dest) ? out as Data : nil
    }
}
