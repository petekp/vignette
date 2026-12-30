import QuartzCore

/// A sent comment's pins on the corner of a card, until the session's work on the comment is done.
struct SentPins: Equatable {
    enum Phase: Equatable {
        /// The thinking light runs round them.
        case working
        /// The session holds the comment, and its turn has not started: no light.
        case queued
        /// The session waits on the person: no light.
        case waiting
        /// The turn failed, was stopped or was lost sight of: no light, and they leave with the card.
        case ended
        /// The light spreads and they fold back, starting at this `CACurrentMediaTime`.
        case folding(from: TimeInterval)

        var isLit: Bool {
            switch self {
            case .working, .folding: return true
            case .queued, .waiting, .ended: return false
            }
        }
    }

    /// The send they went with.
    let request: String
    /// In rising order.
    let numbers: [Int]
    let tint: PinGel.Tint
    var phase: Phase = .working
    /// When the flight that still draws them lands, or nil once the card draws them.
    var landsAt: TimeInterval?
    /// When pins that move nothing began to fade in on the card, as those on the windows fade out (Reduce Motion).
    var fadesInFrom: TimeInterval?

    /// Whether they are folding back, or about to. It ends on time, whether or not anything draws them.
    @MainActor func isFolding(at now: TimeInterval) -> Bool {
        guard case .folding(let start) = phase else { return false }
        return now < start + Self.foldLength
    }

    @MainActor static var foldLength: TimeInterval {
        let motion = Settings.shared.motionScale, bloom = Settings.shared.data.ui.pinBloomDuration
        return motion == 0 ? CommentFinish.foldBack.length(bloom: bloom, still: true) : CommentFinish.foldBack.length(bloom: bloom, still: false) * motion
    }
}
