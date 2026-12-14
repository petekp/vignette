import AppKit
import ImageIO

@MainActor
enum Clipboard {
    /// One card's part of a copy: its file as it is, or the rendering of its drawing, whose path the
    /// pins' `words` follow in the text.
    enum Part {
        case file(URL, data: Data? = nil)
        case rendering(PendingRendering, words: String?)
    }

    static func copyFiles(_ urls: [URL]) {
        copy(urls.map { .file($0) })
    }

    struct Copy {
        let shot: Screenshot
        fileprivate let part: Part

        var rendering: PendingRendering? {
            if case .rendering(let pending, _) = part { return pending }
            return nil
        }
    }

    static func copyDrawings(_ drawings: [(Screenshot, Drawing?)], ui: UITweaks,
                             to pasteboard: NSPasteboard = .general) -> [Copy] {
        let copies = RenderingQueue.shared.batch(output: .file, style: ui.textStyle, markStyle: ui.markStyle,
                                                 layout: .withComments(textSize: ui.newTextSize), order: .first) { render in
            drawings.map { shot, current -> Copy in
                guard let drawing = current?.handedOver, !drawing.isEmpty else {
                    return Copy(shot: shot, part: .file(shot.url))
                }
                let pending = render(drawing, shot.url)
                return Copy(shot: shot, part: .rendering(pending, words: Pin.clipboardWords(of: drawing)))
            }
        }
        copy(copies.map(\.part), to: pasteboard)
        return copies
    }

    /// One pasteboard that works everywhere, written at once: an item per part with its file's URL
    /// (chat apps attach them all), every path as text on the first item (terminals paste them), and
    /// the first part's image (single-image targets). A file's URL and image go on now; a rendering's
    /// PNG, TIFF and URL are promised (`RenderingProvider`), so a paste that comes before the rendering
    /// finishes waits for it. A recording goes on as its file only; reading one whole to offer its
    /// bytes would hold the video in memory for a paste target that wants the file anyway. A rendering
    /// that fails takes the whole clipboard back, unless something else was copied since: its path
    /// names a file that never appears.
    static func copy(_ parts: [Part], to pasteboard: NSPasteboard = .general) {
        guard !parts.isEmpty else { return }
        var urls: [URL] = [], words: [URL: String] = [:], renderings: [PendingRendering] = []
        var items: [NSPasteboardItem] = []
        for (i, part) in parts.enumerated() {
            switch part {
            case .file(let url, let prepared):
                urls.append(url)
                let isFirstImage = i == 0 && Screenshot.Kind(of: url) == .image
                let data = isFirstImage ? (prepared ?? (try? Data(contentsOf: url))) : nil
                let item = data.flatMap(imageItem) ?? NSPasteboardItem()
                item.setString(url.absoluteString, forType: .fileURL)
                items.append(item)
            case .rendering(let rendering, let pinWords):
                renderings.append(rendering)
                if let file = rendering.file {
                    urls.append(file)
                    words[file] = pinWords
                }
                items.append(promisedItem(rendering, loggedAs: "clipboard"))
            }
        }
        if !urls.isEmpty { items[0].setString(pathsText(urls, words: words), forType: .string) }
        pasteboard.clearContents()
        pasteboard.writeObjects(items)
        let written = pasteboard.changeCount
        for rendering in renderings {
            rendering.whenDone { output in
                guard output.failure != nil, pasteboard.changeCount == written else { return }
                pasteboard.clearContents()
            }
        }
    }

    /// A rendering as one pasteboard item, before it exists, for a card with a drawing dragged out of
    /// the stack: the same kinds of data `copy` puts on for the rendered file. The path goes on as
    /// text at once, with `words`, the drawing's pins' words, after it; the rest is `promisedItem`.
    static func renderingItem(_ rendering: PendingRendering, loggedAs tag: String, words: String? = nil) -> NSPasteboardItem {
        let item = promisedItem(rendering, loggedAs: tag)
        if let file = rendering.file { item.setString(pathsText([file], words: words.map { [file: $0] } ?? [:]), forType: .string) }
        return item
    }

    /// An item whose PNG, TIFF and file URL are promised, so a paste or a drop that comes before the
    /// rendering finishes waits for it, and one after a rendering that failed gets none of the three.
    /// Each answer logs one `[<tag>] gave` line.
    private static func promisedItem(_ rendering: PendingRendering, loggedAs tag: String) -> NSPasteboardItem {
        let item = NSPasteboardItem()
        item.setDataProvider(RenderingProvider(rendering: rendering, tag: tag), forTypes: [.png, .tiff, .fileURL])
        return item
    }

    static func copyText(_ text: String) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(text, forType: .string)
    }

    /// One path per line, quoted as one shell word (`shellWord`), followed on its line by a space and
    /// its `words` when it has any: a rendering's pins' words (`Pin.clipboardWords`).
    static func pathsText(_ urls: [URL], words: [URL: String] = [:]) -> String {
        urls.map { url in
            let path = shellWord(url.path)
            return words[url].map { "\(path) \($0)" } ?? path
        }.joined(separator: "\n")
    }

    /// `text` as a shell reads one word: as it is when every character is plain, single-quoted otherwise.
    /// Plain is a letter, a digit or one of `-_./,:+@%`. Pasted into a terminal, quoted text stays text:
    /// a `$(…)`, a backtick, a `;` or a glob in it does nothing.
    static func shellWord(_ text: String) -> String {
        text.allSatisfy(isPlainInShell) ? text : shellQuoted(text)
    }

    /// `shellWord` with spaces plain too, for words after a path: a shell splitting them at their spaces
    /// changes nothing they do.
    static func shellWords(_ text: String) -> String {
        text.allSatisfy { $0 == " " || isPlainInShell($0) } ? text : shellQuoted(text)
    }

    private static func isPlainInShell(_ character: Character) -> Bool {
        character.isLetter || character.isNumber || "-_./,:+@%".contains(character)
    }

    private static func shellQuoted(_ text: String) -> String {
        "'" + text.replacingOccurrences(of: "'", with: #"'\''"#) + "'"
    }

    /// The file's bytes go on now, under the type they are: a JPEG or a HEIC capture labelled PNG
    /// fails in a paste target that decodes it as one. A PNG made from another format, and the TIFF,
    /// are a decode and re-encode of the whole image, so they are made only when a paste target asks
    /// for them instead of on every copy. Nil for a file ImageIO cannot read.
    private static func imageItem(_ data: Data) -> NSPasteboardItem? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil), CGImageSourceGetCount(source) > 0,
              let type = CGImageSourceGetType(source) as String? else { return nil }
        let item = NSPasteboardItem()
        let own = NSPasteboard.PasteboardType(type)
        item.setData(data, forType: own)
        item.setDataProvider(ConversionProvider(image: data), forTypes: own == .png ? [.tiff] : [.png, .tiff])
        return item
    }
}

/// Makes the PNG or the TIFF of a copied image when a paste target asks for it. The item retains
/// it until the pasteboard changes. Immutable, so the callback may arrive on any thread.
private final class ConversionProvider: NSObject, NSPasteboardItemDataProvider, @unchecked Sendable {
    private let image: Data
    init(image: Data) { self.image = image }

    func pasteboard(_ pasteboard: NSPasteboard?, item: NSPasteboardItem, provideDataForType type: NSPasteboard.PasteboardType) {
        switch type {
        case .png: if let png = Thumbnailer.png(from: image) { item.setData(png, forType: .png) }
        case .tiff: if let tiff = NSImage(data: image)?.tiffRepresentation { item.setData(tiff, forType: .tiff) }
        default: break
        }
    }
}

/// Answers a paste or a drop of a rendering that may still be running: it waits for it, then gives
/// the PNG, its TIFF, or the written file's URL. A rendering that failed gives nothing. The callback
/// runs on the main thread, which the rendering never needs, so waiting there cannot deadlock, but
/// the app stands still for as long as it waits. `[<tag>] gave type=… after=… waited=…` says when
/// each type was asked for, counted from the item's making, and how long the app stood still for it.
private final class RenderingProvider: NSObject, NSPasteboardItemDataProvider, @unchecked Sendable {
    private let rendering: PendingRendering
    private let tag: String
    private let made = CACurrentMediaTime()
    /// How long a paste waits before it gives up and gets nothing. The newest copy's renderings go
    /// ahead of any that has not started, a Copy on a card's too, so Done's or Cmd+C's waits for at
    /// most two: one of a 3102 by 6780 image took 0.6 s, and 1.2 s behind one already running
    /// (measured 2026-09-23). This leaves room for a Mac about four times slower.
    private static let patience: TimeInterval = 5

    init(rendering: PendingRendering, tag: String) {
        self.rendering = rendering
        self.tag = tag
    }

    func pasteboard(_ pasteboard: NSPasteboard?, item: NSPasteboardItem, provideDataForType type: NSPasteboard.PasteboardType) {
        let asked = CACurrentMediaTime()
        let output = rendering.wait(timeout: Self.patience)
        Log.write("[\(tag)] gave type=\(type.rawValue) after=\(Int((asked - made) * 1000))ms waited=\(Int((CACurrentMediaTime() - asked) * 1000))ms")
        guard let output else {
            Log.write("[clipboard] error the rendering took longer than \(Int(Self.patience)) s; the paste or drop got nothing")
            return
        }
        // A PNG with a failure is a rendering whose file could not be written. It failed, so it
        // gives nothing, as Done's cleared clipboard and a drag's error line say.
        guard output.failure == nil else { return }
        switch type {
        case .png: if let png = output.png { item.setData(png, forType: .png) }
        case .tiff: if let tiff = output.png.flatMap({ NSImage(data: $0)?.tiffRepresentation }) { item.setData(tiff, forType: .tiff) }
        case .fileURL: if let file = output.file { item.setString(file.absoluteString, forType: .fileURL) }
        default: break
        }
    }
}
