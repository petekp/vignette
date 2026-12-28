import QuartzCore

/// The GPU time of each drawing, added from Metal's completion threads, so the log can say whether
/// the sheets keep up with the display.
final class GPUTimes: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    private var total: CFTimeInterval = 0
    private var worst: CFTimeInterval = 0

    func add(_ seconds: CFTimeInterval) {
        guard seconds > 0 else { return }
        lock.withLock { count += 1; total += seconds; worst = max(worst, seconds) }
    }

    func take() -> String {
        lock.withLock {
            defer { count = 0; total = 0; worst = 0 }
            let mean = count > 0 ? total / Double(count) * 1000 : 0
            return String(format: "drawn=%d gpu-ms mean=%.2f max=%.2f", count, mean, worst * 1000)
        }
    }
}

/// When the display showed each frame of one run of sheets, added from Metal's threads, and when the
/// column drew each frame of its own movement beside them.
final class PeelFrames: @unchecked Sendable {
    let gpuTimes = GPUTimes()
    private let lock = NSLock()
    private var shown: [(time: CFTimeInterval, moves: Bool, behind: CFTimeInterval?)] = []
    /// The first delete of the run, its sheets being made, the display showing them flat, and the first moving frame.
    @MainActor private var asked: CFTimeInterval?
    @MainActor private var madeAt: CFTimeInterval?
    @MainActor private var coveredAt: CFTimeInterval?
    @MainActor private var movingAt: CFTimeInterval?
    @MainActor private var column: [(time: CFTimeInterval, moves: Bool)] = []
    /// The last sheet of the run has gone. The column's movement under way is counted to its end.
    @MainActor private(set) var isOver: Bool

    @MainActor init(isOver: Bool = false) { self.isOver = isOver }

    /// The display showed a frame. `due` is the refresh it was drawn for, or nil when it had to wait for the main thread. `moves` says the next one looks different, so it has to follow at once.
    func add(_ time: CFTimeInterval, due: CFTimeInterval?, moves: Bool) {
        guard time > 0 else { return }
        lock.withLock { shown.append((time, moves, due.map { time - $0 })) }
    }

    @MainActor func ask() { asked = asked ?? CACurrentMediaTime() }
    @MainActor func made() { madeAt = madeAt ?? CACurrentMediaTime() }
    @MainActor func covered() { coveredAt = coveredAt ?? CACurrentMediaTime() }
    @MainActor func start(_ time: CFTimeInterval) { movingAt = movingAt ?? time }
    @MainActor func end() { isOver = true }

    /// The column drew a frame. `moves` says cards are still on their way to their slots in it.
    @MainActor func column(moves: Bool) {
        let isMoving = column.last?.moves == true
        guard isMoving || (moves && !isOver) else { return }
        column.append((CACurrentMediaTime(), moves))
    }

    /// The times of one kind of frame, and the gaps between them that are longer than one and a half
    /// refreshes of `period` seconds.
    struct Count: Equatable {
        let frames: Int
        let late: [Late]
        let longest: CFTimeInterval

        /// A frame that came late, and how long after the one before.
        struct Late: Equatable { let time, gap: CFTimeInterval }

        /// `follows` says whether a frame had one to follow it, so the time from one movement to the next is no gap.
        init(_ times: [CFTimeInterval], follows: [Bool]? = nil, period: CFTimeInterval) {
            let gaps = times.indices.dropFirst().filter { follows?[$0 - 1] ?? true }.map { Late(time: times[$0], gap: times[$0] - times[$0 - 1]) }
            frames = times.count
            late = gaps.filter { $0.gap > period * 1.5 }
            longest = gaps.map(\.gap).max() ?? 0
        }
    }

    @MainActor func summary(period: CFTimeInterval) -> String {
        let shown = lock.withLock { shown.sorted { $0.time < $1.time } }
        let sheets = Count(shown.map(\.time), follows: shown.map(\.moves), period: period)
        let cards = Count(column.map(\.time), follows: column.map(\.moves), period: period)
        let behind = shown.compactMap(\.behind), mean = behind.isEmpty ? 0 : behind.reduce(0, +) / Double(behind.count)
        let since = { [asked] (time: CFTimeInterval?) in time.flatMap { time in asked.map { String(Int(((time - $0) * 1000).rounded())) } } ?? "-" }
        return "start-ms=\(since(movingAt)) made-ms=\(since(madeAt)) covered-ms=\(since(coveredAt)) moving-at=\(movingAt.map(Self.clock) ?? "-") "
            + "\(Self.text(sheets, "frames", "")) \(String(format: "behind-ms min=%.1f mean=%.1f max=%.1f", (behind.min() ?? 0) * 1000, mean * 1000, (behind.max() ?? 0) * 1000)) \(Self.text(cards, "column", "column-"))"
    }

    private static func text(_ count: Count, _ name: String, _ prefix: String) -> String {
        let late = count.late.map { clock($0.time) + String(format: "/%.1f", $0.gap * 1000) }.joined(separator: ",")
        return "\(name)=\(count.frames) \(prefix)late=\(count.late.count) \(prefix)longest-ms=\(String(format: "%.1f", count.longest * 1000))"
            + (late.isEmpty ? "" : " \(prefix)late-at=\(late)")
    }

    private static func clock(_ time: CFTimeInterval) -> String {
        Log.stamp.string(from: Date(timeIntervalSinceNow: time - CACurrentMediaTime()))
    }
}
