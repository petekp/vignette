import Foundation
import Darwin

/// Where Done, Send and Copy on a card render: one at a time, off the main thread, straight at the
/// output size. One rendering of the largest capture holds two bitmaps of about 85 MB, so two never
/// run at once.
final class RenderingQueue: @unchecked Sendable {
    static let shared = RenderingQueue()

    /// When a rendering runs. `first` goes ahead of every rendering that has not started, earlier
    /// `first` ones too: a copy's clipboard is promised, the clipboard holds only the newest copy, and
    /// a paste in another app waits for that copy's renderings on this app's main thread.
    enum Order { case inTurn, first }
    enum Output: Equatable { case bytes, file, request }

    private let queue = DispatchQueue(label: "vignette.rendering", qos: .userInitiated)
    /// Writes a PNG already rendered, so a write never waits behind a rendering.
    private let writes = DispatchQueue(label: "vignette.rendering.writes", qos: .userInitiated)
    // Guarded by `lock`. Every rendering adds one job and one block on `queue`, and a block runs
    // whichever job is next when it starts, so `first` jobs overtake the ones already waiting.
    private let lock = NSLock()
    private var waiting = WaitingRenderings<@Sendable () -> Void>()

    /// Rendered files' paths as a JSON array, for the log lines that name them.
    static func paths(_ urls: [URL]) -> String {
        let data = try? JSONEncoder().encode(urls.map(\.path))
        return data.flatMap { String(data: $0, encoding: .utf8) } ?? "[]"
    }

    /// File results have distinct paths beside their source and remain until the person deletes them.
    /// `style` must have been made on the main thread.
    func render(_ drawing: Drawing, imageAt url: URL, output: Output, style: TextStyle, markStyle: MarkStyle,
                layout: Rendering.Layout = .picture, order: Order = .inTurn) -> PendingRendering {
        batch(output: output, style: style, markStyle: markStyle, layout: layout, order: order) { render in
            render(drawing, url)
        }
    }

    /// Each promise belongs to its caller immediately. The jobs enter the queue together, in order.
    func batch<Result>(output: Output, style: TextStyle, markStyle: MarkStyle, layout: Rendering.Layout, order: Order,
                       _ prepare: (_ render: (Drawing, URL) -> PendingRendering) -> Result) -> Result {
        var jobs: [@Sendable () -> Void] = []
        let result = prepare { drawing, url in
            let file = output == .file ? Self.resultURL(beside: url) : nil
            let pending = PendingRendering(file: file)
            if output == .file, file == nil {
                pending.finish(png: nil, failure: .writeFailed("could not name a rendering beside \(url.lastPathComponent)"))
                return pending
            }
            jobs.append { [self] in
                run(drawing, imageAt: url, style: style, markStyle: markStyle, layout: layout, output: output, into: pending)
            }
            return pending
        }
        enqueue(jobs, order: order)
        return result
    }

    private func enqueue(_ jobs: [@Sendable () -> Void], order: Order) {
        lock.withLock { waiting.add(jobs, order: order) }
        for _ in jobs {
            queue.async { [self] in
                let next = lock.withLock { waiting.next() }
                autoreleasepool { next?() }
            }
        }
    }

    /// The PNG `bytes` gives, written to a new result beside `url` once it exists, off the main
    /// thread. A drag renders a drawing ahead of the drag (`DragItems`), and its file is still made
    /// only when the drag begins. A failure of `bytes` is this rendering's failure.
    func file(from bytes: PendingRendering, beside url: URL) -> PendingRendering {
        let file = Self.resultURL(beside: url)
        let pending = PendingRendering(file: file)
        guard let file else {
            pending.finish(png: nil, failure: .writeFailed("could not name a rendering beside \(url.lastPathComponent)"))
            return pending
        }
        bytes.whenDone(on: writes) { output in
            guard let png = output.png, output.failure == nil else { return pending.finish(png: nil, failure: output.failure) }
            do {
                try png.write(to: file, options: .atomic)
                pending.finish(png: png, failure: nil)
            } catch {
                pending.finish(png: png, failure: .writeFailed("could not write \(file.lastPathComponent): \(error.localizedDescription)"))
            }
        }
        return pending
    }

    private static func resultURL(beside source: URL) -> URL? {
        let folder = source.deletingLastPathComponent()
        let nameLimit = pathconf(folder.path, _PC_NAME_MAX)
        let pathLimit = pathconf(folder.path, _PC_PATH_MAX)
        let suffix = "-\(UUID().uuidString.lowercased())\(Config.annotatedSuffix).png"
        var result = folder.appendingPathComponent(suffix)
        guard let pathBytes = result.withUnsafeFileSystemRepresentation({ path in path.map { strlen($0) } }) else { return nil }
        var longestPathBytes = pathBytes
        // Foundation's symlink resolution keeps /var aliases; realpath counts their full spelling.
        if let physicalFolder = realpath(folder.path, nil) {
            let bytes = strlen(physicalFolder)
            longestPathBytes = max(pathBytes, bytes + (bytes == 1 ? 0 : 1) + suffix.utf8.count)
            free(physicalFolder)
        }
        // PATH_MAX includes the terminating NUL; the URL's bytes include the directory separator.
        let available = min((nameLimit > 0 ? Int(nameLimit) : Int(NAME_MAX)) - suffix.utf8.count,
                            (pathLimit > 0 ? Int(pathLimit) : Int(PATH_MAX)) - 1 - longestPathBytes)
        guard available >= 0 else { return nil }
        var prefix = ""
        for character in source.deletingPathExtension().lastPathComponent {
            let next = prefix + String(character)
            let candidate = folder.appendingPathComponent(next + suffix)
            guard let bytes = candidate.withUnsafeFileSystemRepresentation({ path in path.map { strlen($0) } }),
                  bytes - pathBytes <= available else { break }
            prefix = next
            result = candidate
        }
        return result
    }

    private struct YieldToCopy: Error {
        let base: Data
    }

    private func run(_ drawing: Drawing, imageAt url: URL, style: TextStyle, markStyle: MarkStyle, layout: Rendering.Layout,
                     output: Output, into pending: PendingRendering, resuming: Data? = nil) {
        var base = resuming
        let pass: Rendering.PinPass
        if let resuming {
            pass = .resume(base: resuming)
        } else if output == .request, !drawing.pins.isEmpty {
            pass = .send { [self] png in
                // A waiting paste needs the queue. Keep only the encoded base while Copy runs.
                if lock.withLock({ waiting.hasPriorityJob }) { throw YieldToCopy(base: png) }
                base = png
            }
        } else {
            pass = .normal
        }
        do {
            let png = try Rendering.png(of: drawing, imageAt: url, style: style, markStyle: markStyle, layout: layout, pass: pass)
            guard let file = pending.file else { return pending.finish(png: png, failure: nil, base: base) }
            do {
                try png.write(to: file, options: .atomic)
                pending.finish(png: png, failure: nil)
            } catch {
                pending.finish(png: png, failure: .writeFailed("could not write \(file.lastPathComponent): \(error.localizedDescription)"))
            }
        } catch let paused as YieldToCopy {
            enqueue([{ [self] in
                run(drawing, imageAt: url, style: style, markStyle: markStyle, layout: layout,
                    output: output, into: pending, resuming: paused.base)
            }], order: .inTurn)
        } catch let failure as Rendering.Failure {
            pending.finish(png: nil, failure: failure)
        } catch {
            pending.finish(png: nil, failure: .writeFailed("\(error)"))
        }
    }
}

/// The renderings that have not started, in the order they start: `first` ones ahead of `inTurn`
/// ones, the newest call's `first` ones ahead of earlier calls' `first` ones, and otherwise in the
/// order asked. A call's own renderings stay in the order given.
struct WaitingRenderings<Job> {
    private var first: [Job] = []
    private var inTurn: [Job] = []

    mutating func add(_ jobs: [Job], order: RenderingQueue.Order) {
        switch order {
        case .first: first.insert(contentsOf: jobs, at: 0)
        case .inTurn: inTurn.append(contentsOf: jobs)
        }
    }

    var hasPriorityJob: Bool { !first.isEmpty }

    mutating func next() -> Job? {
        if !first.isEmpty { return first.removeFirst() }
        return inTurn.isEmpty ? nil : inTurn.removeFirst()
    }
}

/// A rendering that has been asked for. It can be waited for from any thread, which is what a paste
/// that comes before it finishes does, or heard on the main thread.
final class PendingRendering: @unchecked Sendable {
    let file: URL?
    /// What a rendering left: the PNG when it rendered, the file when it was also written, and why
    /// either did not happen. A PNG with a failure is a rendering whose file could not be written.
    struct Output {
        let png: Data?
        let file: URL?
        let failure: Rendering.Failure?
        let base: Data?
    }

    // `output` is written once, under `lock`, before `done` is signalled.
    private let lock = NSLock()
    private let done = DispatchGroup()
    private var output: Output?

    init(file: URL? = nil) {
        self.file = file
        done.enter()
    }

    func finish(png: Data?, failure: Rendering.Failure?, base: Data? = nil) {
        lock.lock()
        guard output == nil else { lock.unlock(); return }
        output = Output(png: png, file: png != nil && failure == nil ? file : nil, failure: failure, base: base)
        lock.unlock()
        done.leave()
    }

    /// The output once the rendering is done, or nil when it is not done within `timeout`.
    func wait(timeout: TimeInterval) -> Output? {
        guard done.wait(timeout: .now() + timeout) == .success else { return nil }
        lock.lock(); defer { lock.unlock() }
        return output
    }

    /// Whether the rendering is done, without waiting.
    var isDone: Bool { wait(timeout: 0) != nil }

    /// Calls `handler` on the main thread once the rendering is done.
    func whenDone(_ handler: @escaping @MainActor @Sendable (Output) -> Void) {
        whenDone(on: .main) { output in MainActor.assumeIsolated { handler(output) } }
    }

    /// Calls `handler` on the main thread once every one of `renderings` is done, whatever order
    /// they finish in.
    static func whenAllDone(_ renderings: [PendingRendering], _ handler: @escaping @MainActor @Sendable () -> Void) {
        guard let first = renderings.first else {
            DispatchQueue.main.async { MainActor.assumeIsolated { handler() } }
            return
        }
        first.whenDone { _ in whenAllDone(Array(renderings.dropFirst()), handler) }
    }

    /// Calls `handler` on `queue` once the rendering is done.
    func whenDone(on queue: DispatchQueue, _ handler: @escaping @Sendable (Output) -> Void) {
        done.notify(queue: queue) { [self] in
            lock.lock()
            let output = self.output
            lock.unlock()
            guard let output else { return }
            handler(output)
        }
    }
}
