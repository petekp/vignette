import Foundation
import IOKit.ps
import QuartzCore

/// Counts one animation's frames while it runs, and writes one `[frames]` line when it comes to rest, so the log says which rate
/// each animation reached (`docs/rules/motion.md`). Any thread may add to it. It keeps sums, never a list, so it can stay on.
final class FrameMeter: @unchecked Sendable {
    /// What a frame was counted by.
    enum Source: String {
        /// The time the display showed it.
        case display
        /// A refresh at which the display link asked for a step. The display may have shown the step later, or not at all.
        case refresh
        /// The moment SwiftUI drew it, which says as little about the display.
        case draw
    }

    struct Counts: Equatable {
        var frames = 0
        /// Frames that came more than one and a half refreshes after the one before.
        var late = 0
        /// Frames told of after a later one. The gap they fall in was counted whole, so `late` and `longest` can be too high.
        var outOfOrder = 0
        var gaps = 0
        var seconds: CFTimeInterval = 0
        var longest: CFTimeInterval = 0
        var longestAt: CFTimeInterval = 0
        /// The frames whose time behind their refresh is known.
        var timed = 0
        var behind: CFTimeInterval = 0
        var leastBehind = CFTimeInterval.infinity
        var mostBehind: CFTimeInterval = 0
        /// The lowest and highest rate macOS ran the display link at.
        var linkRates: ClosedRange<Double>?

        /// Frames a second, over the time in which each frame had one to follow it.
        var rate: Double { seconds > 0 ? Double(gaps) / seconds : 0 }
    }

    fileprivate struct Run {
        var counts = Counts()
        var last: (time: CFTimeInterval, moves: Bool)?
        var screenRate: Double
    }

    /// A rate this much under the screen's is a slow animation, and its line says what the Mac was doing.
    private static let full = 0.95

    let name: String
    private let source: Source
    private let lock = NSLock()
    private var run: Run

    init(_ name: String, by source: Source, screenRate: Int = 60) {
        self.name = name
        self.source = source
        run = Run(screenRate: Double(screenRate))
    }

    /// The most frames a second the screen can show.
    func use(screenRate: Int) { lock.withLock { run.screenRate = Double(screenRate) } }

    /// A frame at `time`, `behind` seconds after the refresh it was meant for. `moves` says that another has to follow at once, so
    /// the time to the next one counts.
    func add(_ time: CFTimeInterval, behind: CFTimeInterval? = nil, moves: Bool = true) {
        guard time > 0 else { return }
        lock.withLock { run.add(time, behind: behind, moves: moves) }
    }

    /// `link` asked for a step. A link that asks for less than the screen's rate is at rest.
    func refreshed(_ link: CADisplayLink) {
        let most = Double(link.preferredFrameRateRange.maximum), interval = link.targetTimestamp - link.timestamp
        let isAtRest = lock.withLock {
            guard most == 0 || most >= run.screenRate else { return true }
            run.add(link.timestamp, behind: CACurrentMediaTime() - link.timestamp, moves: true)
            guard interval > 0 else { return false }
            let rate = 1 / interval, rates = run.counts.linkRates ?? rate...rate
            run.counts.linkRates = min(rates.lowerBound, rate)...max(rates.upperBound, rate)
            return false
        }
        if isAtRest { rest() }
    }

    /// The animation has come to rest: writes its line, and the next frame begins a new count.
    func rest() {
        let (counts, screenRate) = take()
        guard counts.gaps > 1 else { return }
        Log.write("[frames] \(name) \(Self.line(counts, screenRate: screenRate, by: source))")
    }

    func take() -> (counts: Counts, screenRate: Double) {
        lock.withLock {
            defer { run = Run(screenRate: run.screenRate) }
            return (run.counts, run.screenRate)
        }
    }

    // MARK: The line

    static func line(_ counts: Counts, screenRate: Double, by source: Source) -> String {
        let link = counts.linkRates.map { rates in
            let low = Int(rates.lowerBound.rounded()), high = Int(rates.upperBound.rounded())
            return low == high ? " link=\(low)" : " link=\(low)-\(high)"
        }
        var line = "screen=\(Int(screenRate))\(link ?? "") rate=\(String(format: "%.1f", counts.rate)) by=\(source.rawValue) "
            + "frames=\(counts.frames) late=\(counts.late) longest-ms=\(milliseconds(counts.longest))"
        if counts.late > 0 { line += " longest-at=\(clock(counts.longestAt))" }
        if counts.outOfOrder > 0 { line += " out-of-order=\(counts.outOfOrder)" }
        if counts.timed > 0 {
            line += " behind-ms min=\(milliseconds(counts.leastBehind)) mean=\(milliseconds(counts.behind / Double(counts.timed))) max=\(milliseconds(counts.mostBehind))"
        }
        return counts.rate < screenRate * full ? line + " " + conditions() : line
    }

    /// What can make macOS run a display slower than it can go.
    private static func conditions() -> String {
        let process = ProcessInfo.processInfo
        let power = IOPSGetProvidingPowerSourceType(IOPSCopyPowerSourcesInfo().takeRetainedValue()).takeUnretainedValue() as String
        return "power=\(power == kIOPMACPowerKey ? "ac" : "battery") low-power=\(process.isLowPowerModeEnabled) thermal=\(process.thermalState.rawValue)"
    }

    private static func milliseconds(_ seconds: CFTimeInterval) -> String { String(format: "%.1f", seconds * 1000) }

    /// The log's own clock at `time`, to read beside its other lines.
    static func clock(_ time: CFTimeInterval) -> String {
        Log.stamp.string(from: Date(timeIntervalSinceNow: time - CACurrentMediaTime()))
    }
}

private extension FrameMeter.Run {
    mutating func add(_ time: CFTimeInterval, behind: CFTimeInterval?, moves: Bool) {
        counts.frames += 1
        if let behind {
            counts.timed += 1
            counts.behind += behind
            counts.leastBehind = min(counts.leastBehind, behind)
            counts.mostBehind = max(counts.mostBehind, behind)
        }
        if let last, time < last.time {
            counts.outOfOrder += 1
            let splitsACountedGap = last.time - time < counts.seconds
            if splitsACountedGap { counts.gaps += 1 }
            return
        }
        defer { last = (time, moves) }
        guard let last, last.moves, time > last.time else { return }
        let gap = time - last.time
        counts.gaps += 1
        counts.seconds += gap
        if gap > 1.5 / screenRate { counts.late += 1 }
        if gap > counts.longest { (counts.longest, counts.longestAt) = (gap, time) }
    }
}
