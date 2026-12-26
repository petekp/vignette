import AppKit
import AVFoundation
import ImageIO
import QuickLookThumbnailing

/// Downsampled copies of screenshots, cached by file and size. Decoding a whole screenshot for a
/// card wastes memory and Core Animation's minification shimmers; ImageIO resamples
/// during decode instead. The cache is what makes the stack appear at once: it is warmed at
/// launch and whenever a screenshot lands, so opening the stack rarely decodes anything. The cache
/// is bounded by `budgetBytes`, least recently used first, so a long session stays flat.
/// `@unchecked Sendable`: every access to the mutable state below is inside `lock`/`unlock`, which
/// is what actually makes it safe across the concurrent `queue`.
enum Thumbnailer: @unchecked Sendable {
    private struct Version: Hashable {
        let device: dev_t
        let inode: ino_t
        let size: off_t
        let seconds: Int
        let nanoseconds: Int

        init?(_ url: URL) {
            var info = stat()
            guard stat(url.path, &info) == 0 else { return nil }
            device = info.st_dev
            inode = info.st_ino
            size = info.st_size
            seconds = info.st_mtimespec.tv_sec
            nanoseconds = info.st_mtimespec.tv_nsec
        }
    }

    private struct Entry {
        let version: Version
        let maxPixel: Int
        let space: CGColorSpace?
        let image: NSImage
        let bytes: Int
        let preview: Bool
    }

    private typealias Completion = @MainActor @Sendable (NSImage?, Header?) -> Void
    private final class Load {
        let version: Version
        let space: CGColorSpace?
        let maxPixel: Int
        let preview: Bool
        let caches: Bool
        var callbacks: [Completion] = []

        init(_ version: Version, _ space: CGColorSpace?, _ maxPixel: Int, preview: Bool, caches: Bool) {
            self.version = version
            self.space = space
            self.maxPixel = maxPixel
            self.preview = preview
            self.caches = caches
        }
    }

    nonisolated(unsafe) private static var loading: [String: [Load]] = [:]
    private static let lock = NSLock()
    nonisolated(unsafe) private static var cache: [String: Entry] = [:]
    /// Keys from least to most recently used.
    nonisolated(unsafe) private static var order: [String] = []
    nonisolated(unsafe) private static var bytes = 0
    /// What a file's header says, by path, valid while the file's `Version` matches; reading a header is a
    /// file open per card, and a recording's is an AVFoundation load.
    nonisolated(unsafe) private static var headers: [String: (version: Version, header: Header)] = [:]
    /// A file's size in points as displayed and, for a recording, its length. `exact` is false for a
    /// shape taken from iCloud's thumbnail of a file that is not downloaded: right in proportion only.
    /// `pixels` is an image's size in px as displayed (`PixelSize`), which a file with no DPI gives as
    /// its size in points too; nil for a recording and for a shape taken from iCloud's thumbnail.
    struct Header { let size: NSSize; let duration: TimeInterval?; var exact = true; var pixels: NSSize? = nil }
    /// Each file's brightness, from its first decode, which is a card's when it opens from the stack. A later
    /// decode gives slightly different values, and a pin's edge could change with them. By `Version`, which a rename leaves as it was.
    nonisolated(unsafe) private static var luminances: [Version: LivePacket.Luminance] = [:]
    /// Decoded pixels the cache may hold, as RGBA bytes. About 30 cards at Retina card size plus a few
    /// screen-size flight decodes fit.
    nonisolated(unsafe) private static var budget = 96 << 20
    private static let queue = DispatchQueue(label: "vignette.thumbnails", qos: .userInitiated, attributes: .concurrent)

    static var budgetBytes: Int {
        get { lock.lock(); defer { lock.unlock() }; return budget }
        set { lock.lock(); budget = newValue; evict(); lock.unlock() }
    }

    static var cacheBytes: Int { lock.lock(); defer { lock.unlock() }; return bytes }

    /// The screenshot's size in points, from the file header only: its pixels as displayed, turned by
    /// its orientation flag, scaled by the file's DPI, which is what `NSImage.size` reports for a
    /// Retina capture. A recording carries no DPI, so its
    /// size is in pixels; only its shape is used, since a recording never reaches the annotator.
    /// Reads the file, so a file that is not downloaded is downloaded first: the main thread asks
    /// `lookUp` instead.
    static func pointSize(of url: URL) -> NSSize? { header(of: url)?.size }

    /// A recording's length in seconds; nil for an image. Reads the file, as `pointSize` does.
    static func duration(of url: URL) -> TimeInterval? { header(of: url)?.duration }

    /// The brightness of the image under `drawing`, in its px. A decode works it out on its own thread, since that
    /// reads every pixel. A file rewritten or gone since keeps the value it had until it is decoded again.
    /// `picture` is what is shown of the file, read here only when no decode's value is left.
    static func luminance(under drawing: Drawing, in picture: @autoclosure () -> CGImage?) -> LivePacket.Luminance? {
        let version = Version(URL(fileURLWithPath: drawing.key))
        let kept = lock.withLock { version.flatMap { luminances[$0] } ?? headers[drawing.key].flatMap { luminances[$0.version] } }
        return kept?.filling(drawing.pixels.bounds) ?? picture().flatMap { LivePacket.Luminance($0, frame: drawing.pixels.bounds) }
    }

    static func lookUp(_ url: URL) -> Lookup {
        if isDataless(url) { return .notDownloaded(kept(url)) }
        return header(of: url).map { .read($0) } ?? .unreadable
    }

    private static func kept(_ url: URL) -> Header? {
        let version = Version(url)
        lock.lock(); defer { lock.unlock() }
        guard let hit = headers[url.path], hit.version == version else { return nil }
        return hit.header
    }

    /// Downloads a file that is not downloaded by reading its header on the thumbnail queue, so the
    /// editor, which reads the file on the main thread when it opens, finds its bytes here.
    static func download(_ url: URL, completion: @escaping @MainActor @Sendable (Header?) -> Void = { _ in }) {
        queue.async {
            let header = self.read(url)
            DispatchQueue.main.async { MainActor.assumeIsolated { completion(header) } }
        }
    }

    private static func header(of url: URL) -> Header? {
        if let hit = kept(url), hit.exact { return hit }
        return read(url)
    }

    private static func read(_ url: URL) -> Header? {
        let version = Version(url)
        let read = Screenshot.Kind(of: url) == .recording ? readRecording(url) : readImageHeader(of: url)
        guard let header = read else { return nil }
        if let version, version == Version(url) { lock.lock(); headers[url.path] = (version, header); lock.unlock() }
        return header
    }

    /// A cached decode of at least `maxPixel` on the longest side in `space`, if the file has not changed.
    static func cached(at url: URL, maxPixel: Int, space: CGColorSpace?) -> NSImage? {
        guard let version = Version(url) else { return nil }
        return lock.withLock { cached(url.path, version: version, maxPixel: maxPixel, space: space, preview: false) }
    }

    private static func cached(_ path: String, version: Version, maxPixel: Int, space: CGColorSpace?, preview: Bool) -> NSImage? {
        guard let entry = cache[path], entry.version == version, entry.maxPixel >= maxPixel,
              entry.space == space, preview || !entry.preview else { return nil }
        touch(path)
        return entry.image
    }

    /// The `maxPixel` for an image drawn at screen size: a card in flight and the screenshot in the
    /// editor. Both ask for it so the cache holds one decode for the two of them; the cache is keyed
    /// on `maxPixel` and the colour space, so two expressions that drifted apart would silently hold two.
    static func screenPixels(on screen: NSScreen) -> Int {
        Int(ceil(max(screen.visibleFrame.width, screen.visibleFrame.height) * screen.backingScaleFactor))
    }

    /// A decoded copy whose longest side is at most `maxPixel` pixels, in `space`: the colour space
    /// of the screen it will be shown on (`NSScreen.colorSpace`), or nil for the file's own. Cached
    /// unless `caches` is false: a card of an older chunk would push the newest cards' pictures out.
    /// For a recording, its first frame.
    static func image(at url: URL, maxPixel: Int, space: CGColorSpace?, caches: Bool = true) -> NSImage? {
        guard let version = Version(url) else { return nil }
        let request = Load(version, space, maxPixel, preview: false, caches: caches)
        if let hit = lock.withLock({ cached(url.path, version: version, maxPixel: maxPixel, space: space, preview: false) }) { return hit }
        return decode(url, request)
    }

    private static func decode(_ url: URL, _ request: Load) -> NSImage? {
        let decoded: CGImage?
        if request.preview {
            decoded = cloudThumbnail(url, maxPixel: request.maxPixel)
        } else if Screenshot.Kind(of: url) == .recording {
            decoded = posterFrame(url, maxPixel: request.maxPixel)
        } else {
            decoded = thumbnail(url, maxPixel: request.maxPixel)
        }
        guard let decoded else { return nil }
        let cg = converted(decoded, to: request.space)
        guard Version(url) == request.version else { return nil }
        let image = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
        let hasLuminance = lock.withLock { luminances[request.version] != nil }
        let luminance = hasLuminance ? nil : LivePacket.Luminance(cg, frame: CGRect(x: 0, y: 0, width: cg.width, height: cg.height))
        lock.withLock {
            if let luminance, luminances[request.version] == nil { luminances[request.version] = luminance }
            if request.caches {
                insert(url.path, Entry(version: request.version, maxPixel: request.maxPixel, space: request.space,
                                       image: image, bytes: cg.width * cg.height * 4, preview: request.preview))
            }
            if request.preview, headers[url.path]?.version != request.version {
                headers[url.path] = (request.version, Header(size: image.size, duration: nil, exact: false))
            }
        }
        return image
    }

    private static func thumbnail(_ url: URL, maxPixel: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    /// The image redrawn in `space`. Core Animation converts an image in any other space at the first
    /// commit that shows it, on the main thread: 21 ms for a 3024x1964 sRGB image, against 0.05 ms
    /// once redrawn here. The redraw is 8-bit, so a deeper image is left as it is.
    private static func converted(_ image: CGImage, to space: CGColorSpace?) -> CGImage {
        guard let space, image.colorSpace != space, image.bitsPerComponent == 8 else { return image }
        let opaque = [.none, .noneSkipFirst, .noneSkipLast].contains(image.alphaInfo)
        let info = CGBitmapInfo.byteOrder32Little.rawValue
            | (opaque ? CGImageAlphaInfo.noneSkipFirst : .premultipliedFirst).rawValue
        guard let context = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8,
                                      bytesPerRow: 0, space: space, bitmapInfo: info) else { return image }
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return context.makeImage() ?? image
    }

    /// Quick Look answers for a file that is not downloaded from iCloud's own thumbnail, without
    /// downloading it.
    private static func cloudThumbnail(_ url: URL, maxPixel: Int) -> CGImage? {
        let request = QLThumbnailGenerator.Request(fileAt: url, size: CGSize(width: maxPixel, height: maxPixel),
                                                   scale: 1, representationTypes: .thumbnail)
        let done = DispatchSemaphore(value: 0)
        nonisolated(unsafe) var thumbnail: CGImage?
        QLThumbnailGenerator.shared.generateBestRepresentation(for: request) { representation, _ in
            thumbnail = representation?.cgImage
            done.signal()
        }
        // Offline, iCloud may not answer at all; the card then keeps its matte.
        if done.wait(timeout: .now() + 20) == .timedOut { QLThumbnailGenerator.shared.cancel(request) }
        return thumbnail
    }

    /// A recording's first frame, no larger than `maxPixel` on its long side, or whole for 0. About
    /// 90 ms, most of it decoding video, so it runs off the main thread: on `queue` for a card.
    static func posterFrame(_ url: URL, maxPixel: Int) -> CGImage? {
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: maxPixel, height: maxPixel)
        let done = DispatchSemaphore(value: 0)
        nonisolated(unsafe) var frame: CGImage?
        generator.generateCGImageAsynchronously(for: .zero) { image, _, _ in
            frame = image
            done.signal()
        }
        done.wait()
        return frame
    }

    // MARK: Cache bookkeeping, all under `lock`

    private static func insert(_ key: String, _ entry: Entry) {
        if let old = cache[key] {
            if old.version == entry.version, old.space == entry.space {
                if !old.preview && entry.preview { return }
                if old.preview == entry.preview && old.maxPixel >= entry.maxPixel { return }
            }
            bytes -= old.bytes
        }
        cache[key] = entry
        bytes += entry.bytes
        touch(key)
        evict()
    }

    private static func touch(_ key: String) {
        if let i = order.firstIndex(of: key) { order.remove(at: i) }
        order.append(key)
    }

    /// The newest entry stays even if it alone exceeds the budget, so a request is never answered from nothing.
    private static func evict() {
        while bytes > budget, order.count > 1, let key = order.first {
            order.removeFirst()
            if let entry = cache.removeValue(forKey: key) { bytes -= entry.bytes }
        }
    }

    typealias CurrentURL = @MainActor @Sendable () -> URL?

    static func load(at url: URL, maxPixel: Int, space: CGColorSpace?, current: CurrentURL? = nil,
                     completion: @escaping @MainActor @Sendable (NSImage?) -> Void) {
        request(url, maxPixel: maxPixel, space: space, card: false, caches: true, current: current) { image, _ in completion(image) }
    }

    static func loadCard(at url: URL, maxPixel: Int, space: CGColorSpace?, caches: Bool = true, current: CurrentURL? = nil,
                         completion: @escaping @MainActor @Sendable (NSImage?, Header?) -> Void) {
        request(url, maxPixel: maxPixel, space: space, card: true, caches: caches, current: current, completion: completion)
    }

    static func warm(_ items: [(url: URL, maxPixel: Int)], space: CGColorSpace?) {
        for item in items { request(item.url, maxPixel: item.maxPixel, space: space, card: true, caches: true, completion: nil) }
    }

    private static func request(_ url: URL, maxPixel: Int, space: CGColorSpace?, card: Bool, caches: Bool,
                                current: CurrentURL? = nil, retry: Bool = true, completion: Completion?) {
        queue.async {
            let version = Version(url)
            let deliver: Completion = { image, header in
                guard let completion else { return }
                let latest: URL
                if let current {
                    guard let actual = current() else { return }
                    latest = actual
                } else {
                    latest = url
                }
                if latest == url, version == Version(latest) { return completion(image, header) }
                guard retry else { return completion(nil, nil) }
                request(latest, maxPixel: maxPixel, space: space, card: card, caches: caches, current: current,
                        retry: false, completion: completion)
            }
            guard let version else {
                if completion != nil { DispatchQueue.main.async { deliver(nil, nil) } }
                return
            }
            let path = url.path
            let preview = card && isDataless(url)
            lock.lock()
            if let hit = cached(path, version: version, maxPixel: maxPixel, space: space, preview: preview) {
                lock.unlock()
                if completion != nil {
                    let header = kept(url)
                    DispatchQueue.main.async { deliver(hit, header) }
                }
                return
            }
            let active = loading[path]?.first {
                $0.version == version && $0.preview == preview && $0.caches == caches && $0.space == space && $0.maxPixel >= maxPixel
            }
            if let active {
                if completion != nil { active.callbacks.append(deliver) }
                lock.unlock()
                return
            }
            let load = Load(version, space, maxPixel, preview: preview, caches: caches)
            if completion != nil { load.callbacks.append(deliver) }
            loading[path, default: []].append(load)
            lock.unlock()

            let image = decode(url, load)
            let callbacks = lock.withLock {
                loading[path]?.removeAll { $0 === load }
                if loading[path]?.isEmpty == true { loading[path] = nil }
                return load.callbacks
            }
            guard !callbacks.isEmpty else { return }
            let header = kept(url)
            DispatchQueue.main.async { for callback in callbacks { callback(image, header) } }
        }
    }
}
