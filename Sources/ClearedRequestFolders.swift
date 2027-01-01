import Darwin
import Foundation
import os

/// What `ScreenshotRequests` remembers about its cleared requests' folders between inventories of
/// the screenshots folder, which every stack open takes. Each fact only lets a
/// check be skipped that would have found nothing to do. Nothing is removed on a remembered fact.
final class ClearedRequestFolders: Sendable {
    let root: URL
    /// `root`'s path, so a request folder's stamp is read without building its URL.
    private let rootPath: String
    /// Where `remove` puts folders until they are deleted. Its name is no request's id, so no launch loads one.
    private var removedPath: String { rootPath + "/removed" }
    private let facts = OSAllocatedUnfairLock(initialState: Facts())
    private let queue = DispatchQueue(label: "vignette.cleared-requests", qos: .utility)

    private struct Facts {
        /// `request.json`'s modification date, which is when its request was cleared, as last read.
        /// Every write of a record calls `forget`. Pruning skips a request this date says is too young,
        /// and reads the date from disk again before it removes anything.
        var clearedOn: [String: Date] = [:]
        /// The request folder's stamp when its sent image and submissions were last found gone. A
        /// reply helper can stage a submission after the clear. That adds an entry to the folder, which
        /// changes the stamp, so the next inventory looks again.
        var payloadsGone: [String: Stamp] = [:]
    }

    init(root: URL) {
        self.root = root
        rootPath = root.path
    }

    struct Stamp: Equatable {
        let inode: UInt64
        let seconds: Int
        let nanoseconds: Int

        var date: Date { Date(timeIntervalSince1970: TimeInterval(seconds) + TimeInterval(nanoseconds) / 1e9) }

        init?(_ path: String) {
            var info = stat()
            guard stat(path, &info) == 0 else { return nil }
            inode = UInt64(info.st_ino)
            seconds = info.st_mtimespec.tv_sec
            nanoseconds = info.st_mtimespec.tv_nsec
        }
    }

    /// When the request was cleared. `fresh` reads the date from disk even when one is remembered.
    func clearedOn(_ id: String, fresh: Bool = false) -> Date? {
        if !fresh, let date = facts.withLock({ $0.clearedOn[id] }) { return date }
        let file = ReplyProtocol.requestDirectory(root: root, requestID: id).appendingPathComponent(ScreenshotRequests.recordFileName)
        let date = (try? FileManager.default.attributesOfItem(atPath: file.path))?[.modificationDate] as? Date
        facts.withLock { $0.clearedOn[id] = date }
        return date
    }

    /// `removePayloads` for each of `ids`, off the main thread. It reads every folder's stamp, and
    /// hundreds of them can take several frames when the system no longer has them in memory.
    func sweepPayloads(of ids: [String]) {
        queue.async { for id in ids { self.removePayloads(of: id) } }
    }

    /// Removes the sent image, its copy without pins, its pins and the submissions from a cleared request's folder, unless a pass
    /// found them gone and the folder's stamp has not changed since.
    func removePayloads(of id: String, now: Date = Date()) {
        let before = Stamp(rootPath + "/" + id)
        if let before, facts.withLock({ $0.payloadsGone[id] }) == before { return }
        let directory = ReplyProtocol.requestDirectory(root: root, requestID: id)
        var allAbsent = true
        for name in ["image.png", "base.png", "pins.json", "submissions"] {
            let url = directory.appendingPathComponent(name)
            guard FileManager.default.fileExists(atPath: url.path) else {
                // `fileExists` is false on any failure, such as a folder that cannot be searched
                // or a dangling link. Only a missing name lets the pass count as finished.
                if !Self.isMissing(url.path) { allAbsent = false }
                continue
            }
            allAbsent = false
            do { try FileManager.default.removeItem(at: url) }
            catch { Log.write("[requests] error cleanup \(id): \(error.localizedDescription)") }
        }
        // The stamp is read before the pass looks, so an entry added during the pass changes it.
        // It is kept only once it is two seconds old, so a file system that stores whole seconds
        // still gives a later change a different stamp.
        let settled = allAbsent && before.map { now.timeIntervalSince($0.date) > 2 } == true
        facts.withLock { $0.payloadsGone[id] = settled ? before : nil }
    }

    /// Takes the request's folder out of the requests in one step, and deletes it off the main thread. False when it could not be
    /// taken out, and then it is whole.
    func remove(_ id: String) -> Bool {
        let removed = removedPath + "/" + id
        try? FileManager.default.createDirectory(atPath: removedPath, withIntermediateDirectories: true)
        guard rename(rootPath + "/" + id, removed) == 0 else { return false }
        forget(id)
        queue.async {
            do { try FileManager.default.removeItem(atPath: removed) }
            catch where (error as NSError).code == NSFileNoSuchFileError {}
            catch { Log.write("[requests] error cleanup \(id): \(error.localizedDescription)") }
        }
        return true
    }

    /// Deletes what a launch that ended had taken out and not deleted yet.
    func finishRemoving() { queue.async { try? FileManager.default.removeItem(atPath: self.removedPath) } }

    private static func isMissing(_ path: String) -> Bool {
        var info = stat()
        return lstat(path, &info) != 0 && errno == ENOENT
    }

    /// Drops both facts, when the request's record is written or its folder removed.
    func forget(_ id: String) {
        facts.withLock {
            $0.clearedOn[id] = nil
            $0.payloadsGone[id] = nil
        }
    }
}
