import Foundation
import ImageIO

extension ScreenshotWatcher {
    struct Capture: Sendable {
        let key: ScreenshotKey
        let imageData: Data?
        let identity: FileIdentity?

        var isCurrent: Bool {
            guard imageData != nil else { return true }
            guard let identity else { return false }
            return identity == ScreenshotWatcher.identity(of: key.url)
        }
    }

    static func completeCapture(_ key: ScreenshotKey, prepareImage: Bool) -> Capture? {
        let url = key.url
        if Screenshot.Kind(of: url) == .recording {
            guard Thumbnailer.pointSize(of: url) != nil else { return nil }
            return Capture(key: key, imageData: nil, identity: identity(of: url))
        }
        let before = identity(of: url)
        let data = prepareImage && before != nil ? (try? Data(contentsOf: url)) : nil
        guard isCompleteImage(url, data: data) else { return nil }
        let capture = Capture(key: key, imageData: data, identity: before)
        return capture.isCurrent ? capture : nil
    }

    /// ImageIO can report a complete header while a synced file is still arriving.
    static func isCompleteImage(_ url: URL, data: Data? = nil) -> Bool {
        let source: CGImageSource?
        if let data { source = CGImageSourceCreateWithData(data as CFData, nil) }
        else { source = CGImageSourceCreateWithURL(url as CFURL, nil) }
        guard let source else { return false }
        return CGImageSourceCreateImageAtIndex(source, 0, nil) != nil
    }

    /// The formats screencapture can write that the app can show.
    static let candidateExtensions: Set<String> = Set(["png", "jpg", "jpeg", "heic"]).union(Screenshot.recordingExtensions)

    static func isCandidate(_ name: String) -> Bool {
        let lower = name.lowercased()
        guard !lower.hasPrefix("."), !lower.contains(Config.annotatedSuffix) else { return false }
        return candidateExtensions.contains((lower as NSString).pathExtension)
    }

    static func identity(from values: URLResourceValues?) -> FileIdentity? {
        guard let date = values?.contentModificationDate, let file = values?.fileIdentifier,
              let size = values?.fileSize else { return nil }
        return FileIdentity(file: file, size: size, modified: date)
    }

    static func identity(of url: URL) -> FileIdentity? {
        identity(from: try? url.resourceValues(forKeys: [.contentModificationDateKey, .fileIdentifierKey, .fileSizeKey]))
    }

    static func modificationDate(of url: URL) -> Date? {
        try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
    }

    /// The newest `limit` of `files` that `include` takes, newest first, plus the count of `files`.
    /// Ties fall to the name, which carries the capture time for a screenshot. It runs on the main
    /// thread as the stack opens and a folder can hold thousands, so it never sorts them all, and a
    /// file is made a key, about 3 µs, only when it is newer than one of the `limit` found so far.
    static func recent(from files: [String: Date], in folder: URL, limit: Int,
                       include: (ScreenshotKey) -> Bool = { _ in true }) -> (recent: [ScreenshotKey], files: Int) {
        guard limit > 0 else { return ([], files.count) }
        func newer(_ a: (key: String, value: Date), _ b: (key: String, value: Date)) -> Bool {
            a.value != b.value ? a.value > b.value : a.key > b.key
        }
        var recent: [(file: (key: String, value: Date), key: ScreenshotKey)] = []
        for file in files {
            if recent.count == limit, let oldest = recent.last, !newer(file, oldest.file) { continue }
            let key = ScreenshotKey(folder: folder, name: file.key)
            guard include(key) else { continue }
            let place = recent.firstIndex { newer(file, $0.file) } ?? recent.endIndex
            recent.insert((file, key), at: place)
            if recent.count > limit { recent.removeLast() }
        }
        return (recent.map(\.key), files.count)
    }
}
