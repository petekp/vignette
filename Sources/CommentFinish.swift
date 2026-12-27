import CoreGraphics
import QuartzCore

/// How a comment's pin looks at one moment. As it starts out, it is whole and at rest.
struct CommentPinLook: Equatable {
    /// The thinking light on the teardrop's edge. Its places and lengths are in turns round the edge.
    struct Light: Equatable {
        var start: CGFloat
        var length: CGFloat
        /// How far its shorter, brighter strokes have grown to its whole length, 0 to 1.
        var evenness: CGFloat = 0
        var brightness: CGFloat
    }

    /// The share of its size the pin has, out of its tip, and of its width an area's outline has.
    var size: CGFloat = 1
    var opacity: CGFloat = 1
    var light: Light?
}

/// A way a comment can finish once its work is done. Each is a function of the time since it began, so it can be
/// slowed, held and played again. The green check is live ink's own (`LiveMarksLayer.finish`).
enum CommentFinish: String, CaseIterable, Identifiable {
    case foldBack, greenCheck

    var id: String { rawValue }

    /// What a finish starts from.
    struct Start {
        var light: CommentPinLook.Light
        /// How long a pin takes to bloom.
        var bloom: Double
    }

    var label: String {
        switch self {
        case .foldBack: "Fold back"
        case .greenCheck: "Green check"
        }
    }

    var summary: String {
        switch self {
        case .foldBack: "The thinking light closes into a full bright rim, and the pin folds back into its tip, the way it bloomed."
        case .greenCheck: "What setup and the demo play today: a flat green copy fades in over the pin, and a check rises behind it."
        }
    }

    /// What it does with Reduce Motion.
    var stillSummary: String {
        switch self {
        case .foldBack: "With Reduce Motion, the pin's whole rim brightens and holds, then the pin fades."
        case .greenCheck: "With Reduce Motion, the pin fades, as it does in setup and the demo today."
        }
    }

    // MARK: Times, at full motion

    private static let closing: Double = 0.45
    private static let brightHold: Double = 0.65
    private static let lightFade: Double = 0.2
    /// The share of its size under which a folding pin fades. Its white border keeps its width at every size, so
    /// without a fade a white frame round the whole area would go in one step.
    private static let fadesUnder: CGFloat = 0.5
    /// With Reduce Motion: the change fades in, holds, and the pin fades out.
    private static let stillFadesIn: Double = 0.2
    private static let stillStaysUntil: Double = 0.9
    private static let stillLeaving: Double = 0.3

    /// How long it takes, or its still form with `still`.
    func length(bloom: Double, still: Bool) -> Double {
        if still { return self == .greenCheck ? Self.stillLeaving : Self.stillStaysUntil + Self.stillLeaving }
        return switch self {
        case .foldBack: Self.brightHold + bloom
        case .greenCheck: LiveMarksLayer.doneHold + LiveMarksLayer.doneAway
        }
    }

    // MARK: Looks

    /// The pin `time` seconds into its finish. The green check's is the pin under it, since its copy, its check and
    /// its fade are Core Animation's.
    func look(at time: Double, from start: Start, still: Bool) -> CommentPinLook {
        still ? stillLook(at: time, from: start) : movingLook(at: time, from: start)
    }

    private func movingLook(at time: Double, from start: Start) -> CommentPinLook {
        var look = CommentPinLook()
        var running = start.light
        running.start = (running.start + CGFloat(time / LiveMarksLayer.thinkingPeriod)).truncatingRemainder(dividingBy: 1)
        running.brightness *= 1 - Self.faded(time, over: Self.lightFade)
        look.light = running
        switch self {
        case .foldBack:
            let closed = Self.sprung(time, over: Self.closing)
            look.light = CommentPinLook.Light(start: start.light.start, length: start.light.length + (1 - start.light.length) * closed,
                                              evenness: closed, brightness: start.light.brightness + (1 - start.light.brightness) * closed)
            look.size = Self.folded(time - Self.brightHold, over: start.bloom)
            look.opacity = min(look.size / Self.fadesUnder, 1)
        case .greenCheck:
            break
        }
        return look
    }

    private func stillLook(at time: Double, from start: Start) -> CommentPinLook {
        var look = CommentPinLook()
        let changed = Self.faded(time, over: Self.stillFadesIn)
        var light = start.light
        light.brightness *= 1 - changed
        look.light = light
        look.opacity = 1 - Self.faded(time - Self.stillStaysUntil, over: Self.stillLeaving)
        switch self {
        case .foldBack:
            look.light?.brightness = start.light.brightness + (1 - start.light.brightness) * changed
        case .greenCheck:
            look.opacity = 1 - Self.faded(time, over: Self.stillLeaving)
        }
        return look
    }

    // MARK: Curves

    /// How far a spring that settles over `duration` has got, `time` after it was let go: 0 to 1.
    static func sprung(_ time: Double, over duration: Double) -> CGFloat {
        guard time > 0 else { return 0 }
        guard duration > 0, time < duration * 2 else { return 1 }
        return Tween.spring(value: 0, velocity: 0, target: 1, settling: duration, dt: time).value
    }

    /// A bloom played backwards: 1 until it starts, then the share of its size the pin still has, and 0 once it is in.
    private static func folded(_ time: Double, over duration: Double) -> CGFloat {
        guard time > 0 else { return 1 }
        guard time < duration else { return 0 }
        return sprung(duration - time, over: duration) / sprung(duration, over: duration)
    }

    static func faded(_ time: Double, over duration: Double) -> CGFloat {
        LiveVeilOpening.smoothstep(CGFloat(time / duration))
    }
}
