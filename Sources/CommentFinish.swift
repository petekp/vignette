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

    /// Light on its way out from the tip: both ways round an area to its far corner, or as a ring of gel from a point.
    struct Pulse: Equatable {
        /// How far it has gone, 0 to 1.
        var travel: CGFloat
        var brightness: CGFloat
    }

    /// The share of its size the pin has, out of its tip.
    var size: CGFloat = 1
    /// The share of its width an area's outline has.
    var outline: CGFloat = 1
    var opacity: CGFloat = 1
    /// How far its gel has turned to the colour of a resolved comment, 0 to 1.
    var resolved: CGFloat = 0
    var numberOpacity: CGFloat = 1
    var checkOpacity: CGFloat = 0
    /// How much of the check is drawn, 0 to 1.
    var checkDrawn: CGFloat = 1
    var light: Light?
    var pulse: Pulse?
}

/// A way a comment can finish once its work is done. Each is a function of the time since it began, so it can be
/// slowed, held and played again. The green check is live ink's own (`LiveMarksLayer.finish`).
enum CommentFinish: String, CaseIterable, Identifiable {
    case foldBack, pressedCheck, newTint, pulse, greenCheck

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
        case .pressedCheck: "Pressed check"
        case .newTint: "New tint"
        case .pulse: "Pulse"
        case .greenCheck: "Green check"
        }
    }

    var summary: String {
        switch self {
        case .foldBack: "The thinking light closes into a full bright rim, and the pin folds back into its tip, the way it bloomed."
        case .pressedCheck: "The pin gives a little, as if pressed, and its number becomes a check in the same gel."
        case .newTint: "The gel turns to the colour of a resolved comment, still lit from the pointer, and fades."
        case .pulse: "The pin goes into its tip, and one pulse of light runs out from there, round the area when there is one."
        case .greenCheck: "What setup and the demo play today: a flat green copy fades in over the pin, and a check rises behind it."
        }
    }

    /// What it does with Reduce Motion.
    var stillSummary: String {
        switch self {
        case .foldBack, .pulse: "With Reduce Motion, the pin's whole rim brightens and holds, then the pin fades."
        case .pressedCheck: "With Reduce Motion, the number fades into a check, which holds, then the pin fades."
        case .newTint: "With Reduce Motion, the colour fades in and holds, then the pin fades."
        case .greenCheck: "With Reduce Motion, the pin fades, as it does in setup and the demo today."
        }
    }

    // MARK: Times, at full motion

    private static let closing: Double = 0.45
    private static let brightHold: Double = 0.65
    private static let lightFade: Double = 0.2
    /// When a pin that stays to show it is done starts to leave, and how long it takes.
    private static let staysUntil: Double = 1
    private static let leaving: Double = 0.45
    private static let pulseStarts: Double = 0.16
    private static let pulseBrightens: Double = 0.12
    private static let pulseRuns: Double = 0.7
    private static let pulseFades: Double = 0.65
    private static let pulseEnds: Double = 0.95
    /// With Reduce Motion: the change fades in, holds, and the pin fades out.
    private static let stillFadesIn: Double = 0.2
    private static let stillStaysUntil: Double = 0.9
    private static let stillLeaving: Double = 0.3

    /// How long it takes, or its still form with `still`.
    func length(bloom: Double, still: Bool) -> Double {
        if still { return self == .greenCheck ? Self.stillLeaving : Self.stillStaysUntil + Self.stillLeaving }
        return switch self {
        case .foldBack: Self.brightHold + bloom
        case .pressedCheck, .newTint: Self.staysUntil + Self.leaving
        case .pulse: Self.pulseEnds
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
            look.outline = look.size
        case .pressedCheck:
            look.size = 1 - 0.1 * Self.press(time, over: 0.4)
            look.numberOpacity = 1 - Self.faded(time, over: 0.12)
            look.checkOpacity = Self.faded(time - 0.06, over: 0.12)
            look.checkDrawn = Self.sprung(time - 0.08, over: 0.35)
            look.opacity = 1 - Self.faded(time - Self.staysUntil, over: Self.leaving)
        case .newTint:
            look.resolved = Self.sprung(time, over: 0.45)
            look.opacity = 1 - Self.faded(time - Self.staysUntil, over: Self.leaving)
        case .pulse:
            look.size = Self.folded(time, over: start.bloom)
            // Over how far the spring gets, so the light reaches the far corner and leaves none of the outline behind.
            let travel = Self.sprung(time - Self.pulseStarts, over: Self.pulseRuns) / Self.sprung(Self.pulseRuns, over: Self.pulseRuns)
            let brightness = Self.faded(time - Self.pulseStarts, over: Self.pulseBrightens)
                * (1 - Self.faded(time - Self.pulseFades, over: Self.pulseEnds - Self.pulseFades))
            look.pulse = CommentPinLook.Pulse(travel: min(travel, 1), brightness: brightness)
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
        case .foldBack, .pulse:
            look.light?.brightness = start.light.brightness + (1 - start.light.brightness) * changed
        case .pressedCheck:
            look.numberOpacity = 1 - changed
            look.checkOpacity = changed
        case .newTint:
            look.resolved = changed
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

    /// How far down a push on that spring has it: 0, 1 at its deepest, and back to 0.
    private static func press(_ time: Double, over duration: Double) -> CGFloat {
        guard time > 0 else { return 0 }
        let turn = Tween.omega(settling: duration) * time
        return CGFloat(turn * exp(1 - turn))
    }

    static func faded(_ time: Double, over duration: Double) -> CGFloat {
        LiveVeilOpening.smoothstep(CGFloat(time / duration))
    }
}
