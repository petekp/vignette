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

/// The frames of one run of sheets: when the display showed each, when the column drew its own beside them, and
/// how long the first took to come.
final class PeelFrames: @unchecked Sendable {
    let gpuTimes = GPUTimes()
    private let sheets: FrameMeter
    private let column: FrameMeter
    /// The first delete of the run, its sheets being made, the display showing them flat, and the first moving frame.
    @MainActor private var asked: CFTimeInterval?
    @MainActor private var madeAt: CFTimeInterval?
    @MainActor private var coveredAt: CFTimeInterval?
    @MainActor private var movingAt: CFTimeInterval?
    @MainActor private var columnMoves = false
    /// The last sheet of the run has gone. The column's movement under way is counted to its end.
    @MainActor private(set) var isOver: Bool

    @MainActor init(screenRate: Int = 60, isOver: Bool = false) {
        sheets = FrameMeter("peel", by: .display, screenRate: screenRate)
        column = FrameMeter("peel-column", by: .draw, screenRate: screenRate)
        self.isOver = isOver
    }

    /// The display showed a frame. `due` is the refresh it was drawn for, or nil when it had to wait for the main thread. `moves` says the next one looks different, so it has to follow at once.
    func add(_ time: CFTimeInterval, due: CFTimeInterval?, moves: Bool) {
        sheets.add(time, behind: due.map { time - $0 }, moves: moves)
    }

    @MainActor func ask() { asked = asked ?? CACurrentMediaTime() }
    @MainActor func made() { madeAt = madeAt ?? CACurrentMediaTime() }
    @MainActor func covered() { coveredAt = coveredAt ?? CACurrentMediaTime() }
    @MainActor func start(_ time: CFTimeInterval) { movingAt = movingAt ?? time }
    @MainActor func end() { isOver = true }

    /// The column drew a frame. `moves` says cards are still on their way to their slots in it.
    @MainActor func column(moves: Bool) {
        guard columnMoves || (moves && !isOver) else { return }
        columnMoves = moves
        column.add(CACurrentMediaTime(), moves: moves)
    }

    /// Writes the run's lines.
    @MainActor func report() {
        let since = { [asked] (time: CFTimeInterval?) in time.flatMap { time in asked.map { String(Int(((time - $0) * 1000).rounded())) } } ?? "-" }
        Log.write("[peel] start-ms=\(since(movingAt)) made-ms=\(since(madeAt)) covered-ms=\(since(coveredAt)) "
            + "moving-at=\(movingAt.map(FrameMeter.clock) ?? "-") \(gpuTimes.take())")
        sheets.rest()
        column.rest()
    }
}

