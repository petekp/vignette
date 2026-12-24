import AppKit
import os
import Vision

extension LivePacket {
    // MARK: Pieces

    /// Vision's lines, in reading order: top to bottom, and left to right within a row.
    static func read(_ image: CGImage, in reading: Reading? = nil) -> [Line] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        reading?.willPerform(request)
        try? VNImageRequestHandler(cgImage: image).perform([request])
        let found = (request.results ?? []).compactMap { observation -> (VNRecognizedText, CGRect)? in
            guard let text = observation.topCandidates(1).first, text.confidence > 0.3 else { return nil }
            let box = observation.boundingBox
            return (text, CGRect(x: box.minX, y: 1 - box.maxY, width: box.width, height: box.height))
        }
        let rowHeight = (found.map(\.1.height).sorted().dropFirst(found.count / 2).first ?? 0.01) / 2
        let ordered = found.sorted { a, b in
            let rowA = (a.1.midY / rowHeight).rounded(), rowB = (b.1.midY / rowHeight).rounded()
            return rowA == rowB ? a.1.minX < b.1.minX : rowA < rowB
        }
        return ordered.enumerated().map { index, item in
            let text = item.0
            return Line(id: "t\(index + 1)", read: text.string, box: item.1) { range in
                (try? text.boundingBox(for: range)?.boundingBox).map { CGRect(x: $0.minX, y: 1 - $0.maxY, width: $0.width, height: $0.height) }
            }
        }
    }

    private static let readingQueue = DispatchQueue(label: "live ink reading", qos: .userInitiated)
    /// Looks for a window's web page, off Swift's thread pool too. Concurrent, so a slow app holds up only its own lookup.
    static let pageQueue = DispatchQueue(label: "live ink page", qos: .userInitiated, attributes: .concurrent)

    /// Runs `work`, which reads text, off Swift's thread pool and one at a time. The pool has a thread for each
    /// core. Four reads at once on four cores waited on each other inside Vision and none ended, so the ask
    /// waiting for its packet never went (2026-12-24). A cancelled task's work never starts, and a request of Vision's
    /// under way in it is cancelled.
    static func reading<T: Sendable>(_ work: @escaping @Sendable (Reading) throws -> T) async throws -> T {
        let reading = Reading()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                readingQueue.async {
                    continuation.resume(with: Result {
                        if reading.isCancelled { throw CancellationError() }
                        let result = try work(reading)
                        if reading.isCancelled { throw CancellationError() }
                        return result
                    })
                }
            }
        } onCancel: {
            reading.cancel()
        }
    }

    /// One piece of work on `readingQueue`, and the request of Vision's it is on.
    final class Reading: Sendable {
        private let state = OSAllocatedUnfairLock<(isCancelled: Bool, request: VNRequest?)>(uncheckedState: (false, nil))

        var isCancelled: Bool { state.withLockUnchecked { $0.isCancelled } }

        func willPerform(_ request: VNRequest) {
            let isCancelled = state.withLockUnchecked { state in
                state.request = request
                return state.isCancelled
            }
            if isCancelled { request.cancel() }
        }

        func cancel() {
            let request = state.withLockUnchecked { state in
                state.isCancelled = true
                return state.request
            }
            request?.cancel()
        }
    }

    /// Where `capture`'s lines of text are, in global points, from a picture of `frame`.
    static func textFrames(_ capture: CGImage, in frame: CGRect, reading: Reading? = nil) -> [CGRect] {
        textBoxes(capture, in: reading).map {
            CGRect(x: frame.minX + $0.minX * frame.width, y: frame.minY + $0.minY * frame.height,
                   width: $0.width * frame.width, height: $0.height * frame.height)
        }
    }

    /// Where the image's lines of text are, in fractions from its top-left. Vision's fast level
    /// without language correction: on a window of the demo it found 53 of the 55 lines the accurate
    /// level read, in 19 ms rather than 218, where text rectangle detection found 23.
    static func textBoxes(_ image: CGImage, in reading: Reading? = nil) -> [CGRect] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .fast
        request.usesLanguageCorrection = false
        reading?.willPerform(request)
        try? VNImageRequestHandler(cgImage: image).perform([request])
        return (request.results ?? []).map { CGRect(x: $0.boundingBox.minX, y: 1 - $0.boundingBox.maxY, width: $0.boundingBox.width,
                                                    height: $0.boundingBox.height) }
    }

    /// Vision on a small blank image, so both levels' models are loaded before the first ink: the
    /// accurate level's first call took 300 to 480 ms, and later ones 100 to 170 ms for a window, and
    /// the fast level's first glance took 250 to 300 ms against 20 ms after.
    static func warmUp() {
        Task.detached(priority: .utility) {
            guard let context = CGContext(data: nil, width: 240, height: 48, bitsPerComponent: 8, bytesPerRow: 0,
                                          space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return }
            context.setFillColor(CGColor(gray: 1, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: 240, height: 48))
            // A word to find: on a blank image Vision skips the recognizer, which stays unloaded.
            let words = NSAttributedString(string: "Ask about this", attributes: [
                .font: CTFontCreateUIFontForLanguage(.system, 22, nil)!, .foregroundColor: CGColor(gray: 0, alpha: 1),
            ])
            context.textPosition = CGPoint(x: 12, y: 16)
            CTLineDraw(CTLineCreateWithAttributedString(words), context)
            if let image = context.makeImage() {
                _ = read(image)
                _ = textBoxes(image)
            }
        }
    }
}
