import Foundation

extension FolderWrites {
    /// Moves files to and from the Trash, one at a time and in the order asked for, off the main
    /// thread: a move can take seconds in a folder a sync service keeps. What follows a move runs
    /// on the main thread, in the same order.
    @MainActor
    final class Moves {
        typealias Work = @Sendable () -> Void
        private let run: (@escaping Work) -> Void
        /// What follows each move not yet followed up, oldest first. `moved` is signalled once for each.
        private var follow: [() -> Void] = []
        private let moved = DispatchSemaphore(value: 0)
        private let halt = Halt()

        nonisolated private static let queue = DispatchQueue(label: "\(Identity.bundleID).file-moves", qos: .userInitiated)

        /// `run` runs the moves in order. A test passes its own, to hold a move back.
        init(run: @escaping (@escaping Work) -> Void = { Moves.queue.async(execute: $0) }) {
            self.run = run
        }

        /// Runs `moves` after those already asked for, then `then` with what each answered.
        func add<Answer: Sendable>(_ moves: [@Sendable () -> Answer], then: @escaping ([Answer]) -> Void) {
            let answers = Answers<Answer>(), moved = moved, halt = halt
            follow.append { then(answers.all) }
            run {
                for move in moves {
                    guard !halt.isSet else { return }
                    answers.all.append(move())
                }
                moved.signal()
                if Thread.isMainThread { MainActor.assumeIsolated { self.finish(by: .now()) } }
                else { DispatchQueue.main.async { MainActor.assumeIsolated { self.finish(by: .now()) } } }
            }
        }

        /// Follows up the moves that are done, waiting for the rest until `deadline`.
        func finish(by deadline: DispatchTime) {
            while !follow.isEmpty, moved.wait(timeout: deadline) == .success { follow.removeFirst()() }
        }

        /// No move starts from here on. One already under way goes on.
        func stop() { halt.set() }

        /// Written on the moves' queue before `moved` is signalled, and read after the wait for it.
        private final class Answers<Answer>: @unchecked Sendable {
            var all: [Answer] = []
        }

        private final class Halt: @unchecked Sendable {
            private let lock = NSLock()
            private var stopped = false
            var isSet: Bool { lock.withLock { stopped } }
            func set() { lock.withLock { stopped = true } }
        }
    }

    /// A file on its way to the Trash. It is still in the folder until it has moved, and no listing shows it.
    func isLeaving(_ key: ScreenshotKey) -> Bool { leaving.contains(key) }

    func isMoving(_ key: ScreenshotKey) -> Bool { leaving.contains(key) || returning.contains(key) }

    /// Whether a new file may not have the name at `url`: a file has it, or a move under way will leave or take it.
    func isTaken(_ url: URL) -> Bool {
        FileManager.default.fileExists(atPath: url.path)
            || isMoving(ScreenshotKey(folder: url.deletingLastPathComponent(), name: url.lastPathComponent))
    }

    /// Vignette is quitting: the moves asked for get until `deadline`.
    func finishMoves(by deadline: DispatchTime) { moves.finish(by: deadline) }

    /// The last of quitting: a file that has not started for the Trash stays in the folder with its drawing.
    func stopMoves(at deadline: DispatchTime) {
        moves.finish(by: deadline)
        moves.stop()
        let inFolder = { (key: ScreenshotKey) in FileManager.default.fileExists(atPath: key.path) }
        let unfinished = leaving.filter(inFolder) + returning.filter { !inFolder($0) }
        guard !unfinished.isEmpty else { return }
        Commands.error("trash", .writeFailed, "quit before \(unfinished.map(\.name).joined(separator: ", ")) had moved")
    }
}
