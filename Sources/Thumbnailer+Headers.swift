import AppKit
import AVFoundation
import ImageIO

extension Thumbnailer {
    /// True when iCloud Drive has taken the file's bytes off this Mac (Optimize Mac Storage) and left
    /// a placeholder. Any read of such a file, ImageIO's header read and AVFoundation's included,
    /// downloads all of it and waits. `lstat` reads the flag without that.
    static func isDataless(_ url: URL) -> Bool {
        var info = stat()
        return lstat(url.path, &info) == 0 && info.st_flags & UInt32(SF_DATALESS) != 0
    }

    /// A file as the main thread may know it, which never reads a file that is not downloaded.
    enum Lookup {
        case read(Header)
        /// The file's bytes are in iCloud only. The header kept from an earlier read, or the shape of
        /// iCloud's thumbnail once `loadCard` has fetched it, or nil before either.
        case notDownloaded(Header?)
        case unreadable
    }

    /// The first video track's size, turned the way it plays, and the length. The async loads are
    /// waited on here because every caller of `pointSize` expects an answer in the same turn; the
    /// loads finish on AVFoundation's own queues, so waiting on the main thread cannot deadlock.
    /// About 1.4 ms per file, once, since the result is kept.
    static func readRecording(_ url: URL) -> Header? {
        let asset = AVURLAsset(url: url)
        let done = DispatchSemaphore(value: 0)
        nonisolated(unsafe) var header: Header?
        Task.detached {
            defer { done.signal() }
            guard let track = try? await asset.loadTracks(withMediaType: .video).first,
                  let (natural, transform) = try? await track.load(.naturalSize, .preferredTransform),
                  let length = try? await asset.load(.duration) else { return }
            let turned = CGRect(origin: .zero, size: natural).applying(transform)
            guard turned.width != 0, turned.height != 0 else { return }
            header = Header(size: NSSize(width: abs(turned.width), height: abs(turned.height)),
                            duration: length.seconds.isFinite ? length.seconds : nil)
        }
        done.wait()
        return header
    }

    /// An image's size in px as displayed, from the header kept for its card, so the file is opened only when there is none.
    static func pixels(of url: URL) -> PixelSize? {
        header(of: url)?.pixels.map { PixelSize(width: Int($0.width), height: Int($0.height)) }
    }

    static func readImageHeader(of url: URL) -> Header? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let pixels = PixelSize(imageProperties: props) else { return nil }
        let w = Double(pixels.width), h = Double(pixels.height)
        var dpiX = props[kCGImagePropertyDPIWidth] as? Double ?? 72
        var dpiY = props[kCGImagePropertyDPIHeight] as? Double ?? 72
        if PixelSize.turns(props) { swap(&dpiX, &dpiY) }
        return Header(size: NSSize(width: w * 72 / (dpiX > 0 ? dpiX : 72), height: h * 72 / (dpiY > 0 ? dpiY : 72)),
                      duration: nil, pixels: NSSize(width: w, height: h))
    }
}
