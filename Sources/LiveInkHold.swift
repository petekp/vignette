import CoreGraphics
import Foundation

/// The ink drawn or picked in one hold of the chord, and when it joins the note. A mark is pending
/// from the stroke that draws it until the pen has been still for `ui.liveInkHoldSeconds` after a
/// lift, the chord still down: then every pending mark commits, at once, and is the note's ink. A press
/// stops the wait, and the next lift starts it again from its beginning. Letting go of the chord takes
/// the pending ink back (docs/live-ink-note.md).
struct LiveInkHold {
    /// Every mark drawn or picked in this hold and still on the screen, pending or committed.
    private(set) var ink: Set<Mark.ID> = []
    /// The marks still pending, oldest first.
    private(set) var pending: [Mark.ID] = []
    /// The agent's marks that a pending pick took the place of, by the pick, which come back when the
    /// pick is taken back.
    private(set) var picked: [Mark.ID: Picked] = [:]
    /// When the pending ink commits, from the last lift. Nil while the pen is down or nothing is pending.
    private(set) var commitsAt: Date?

    /// An agent's mark a tap made the person's, and the window it was on, or nil for a screen's surface.
    struct Picked: Equatable {
        let mark: Mark
        let window: CGWindowID?
    }

    /// What commits or is taken back at once: the pending marks, oldest first, and the agent's marks
    /// the picks among them took the place of.
    struct Release: Equatable {
        var marks: [Mark.ID] = []
        var picked: [Picked] = []
    }

    func isPending(_ id: Mark.ID) -> Bool { pending.contains(id) }

    /// A stroke drew `id`, or a tap picked `original` and `id` took its place.
    mutating func drew(_ id: Mark.ID, picking original: Picked? = nil) {
        ink.insert(id)
        pending.append(id)
        if let original { picked[id] = original }
    }

    /// The pen went down: the wait stops. Answers whether a wait was running, so its fill goes back.
    @discardableResult
    mutating func pressed() -> Bool {
        defer { commitsAt = nil }
        return commitsAt != nil
    }

    /// The pen came up at `now`: with ink pending, the wait starts again, and this answers when it
    /// ends. With nothing pending there is nothing to wait for.
    mutating func lifted(at now: Date, seconds: TimeInterval) -> Date? {
        commitsAt = pending.isEmpty ? nil : now.addingTimeInterval(max(seconds, 0))
        return commitsAt
    }

    /// Marks erased, or gone with their window, are no longer this hold's. An erase is never undone.
    mutating func removed(_ ids: Set<Mark.ID>) {
        ink.subtract(ids)
        pending.removeAll { ids.contains($0) }
        for id in ids { picked[id] = nil }
        if pending.isEmpty { commitsAt = nil }
    }

    /// The wait ran out, or the chord was cut short: the pending ink is the note's now.
    mutating func commit() -> Release {
        defer { pending = []; picked = [:]; commitsAt = nil }
        return release
    }

    /// The chord was let go before the wait ran out: the pending ink goes, and the agent's marks its
    /// picks took come back.
    mutating func takeBack() -> Release {
        defer { ink.subtract(pending); pending = []; picked = [:]; commitsAt = nil }
        return release
    }

    private var release: Release {
        Release(marks: pending, picked: pending.compactMap { picked[$0] })
    }

    /// When each pending mark's fill runs, from the lift: one front runs through all of them over
    /// `seconds`, the newest first, so each mark takes a share of the time in proportion to its share
    /// of the line. `lengths` are the marks' lengths, newest first. A mark with no length takes none.
    static func fillTimes(lengths: [Double], over seconds: TimeInterval) -> [(start: TimeInterval, duration: TimeInterval)] {
        let total = lengths.reduce(0) { $0 + max($1, 0) }
        guard total > 0 else { return lengths.map { _ in (0, 0) } }
        var start: TimeInterval = 0
        return lengths.map { length in
            let duration = seconds * max(length, 0) / total
            defer { start += duration }
            return (start, duration)
        }
    }
}
