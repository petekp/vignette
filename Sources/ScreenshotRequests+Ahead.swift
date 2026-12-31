import Foundation

/// A live ink comment's picture is written before its request is stored, while the comment's pins fly.
extension ScreenshotRequests {
    /// Where the pictures wait for their requests. Its name is no request's id, so `load` passes over it.
    private var aheadRoot: URL { root.appendingPathComponent("ahead") }

    private func aheadDirectory(_ request: String) -> URL { aheadRoot.appendingPathComponent(request) }

    /// Writes the files of `picture` for `request`, which `send` stores next, off the main thread: a large one would hold up the frames
    /// of what moves meanwhile.
    func storeAhead(_ picture: Picture, of request: String, done: @escaping (Refusal?) -> Void) {
        let directory = aheadDirectory(request)
        DispatchQueue.global(qos: .userInitiated).async {
            var failure: Error?
            do {
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                try picture.store(in: directory)
            } catch { failure = error }
            let refusal = failure.map { error in
                Log.write("[send] error \(CommandError.writeFailed.rawValue) \(directory.path): \(error.localizedDescription)")
                return Refusal(reason: SubmissionOutcome.notSaved(error))
            }
            DispatchQueue.main.async { MainActor.assumeIsolated { done(refusal) } }
        }
    }

    /// Moves the files `storeAhead` wrote into the folder of `request`.
    func takeAhead(_ request: String, into directory: URL) throws {
        let ahead = aheadDirectory(request)
        for file in try FileManager.default.contentsOfDirectory(at: ahead, includingPropertiesForKeys: nil) {
            try FileManager.default.moveItem(at: file, to: directory.appendingPathComponent(file.lastPathComponent))
        }
        remove(ahead)
    }

    /// Takes away the files of a request that is not stored after all.
    func discardAhead(_ request: String) {
        remove(aheadDirectory(request))
        if requests[request] == nil { remove(ReplyProtocol.requestDirectory(root: root, requestID: request)) }
    }

    /// Removes what an earlier launch wrote for requests it never stored. The comment's card and its drawing were on disk first.
    func clearAhead() { remove(aheadRoot) }

    private func remove(_ directory: URL) {
        do { try FileManager.default.removeItem(at: directory) }
        catch where (error as NSError).code == NSFileNoSuchFileError {}
        catch { Log.write("[requests] error cleanup \(directory.lastPathComponent): \(error.localizedDescription)") }
    }
}
