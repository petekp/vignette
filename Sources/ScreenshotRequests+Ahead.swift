import Foundation

/// A live ink comment's picture is written before its request is stored, while the comment's pins fly.
extension ScreenshotRequests {
    /// Writes `picture` into the folder of `request`, which `send` stores next, off the main thread: a large one would hold up the frames
    /// of what moves meanwhile.
    func storeAhead(_ picture: Picture, of request: String, done: @escaping (Refusal?) -> Void) {
        let directory = ReplyProtocol.requestDirectory(root: root, requestID: request)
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

    /// Takes away the picture of a request that is not stored after all.
    func discardAhead(_ request: String) {
        guard requests[request] == nil else { return }
        let directory = ReplyProtocol.requestDirectory(root: root, requestID: request)
        do { try FileManager.default.removeItem(at: directory) }
        catch where (error as NSError).code != NSFileNoSuchFileError { Log.write("[requests] error cleanup \(request): \(error.localizedDescription)") }
        catch {}
    }
}
