import AppKit

/// How far a comment's popover has grown out of its marker, each share from 0 to 1. `PopoverOutline` draws the shape they give.
struct PopoverShares: Equatable {
    var seen: CGFloat
    /// The words' strength, on top of `seen`.
    var words: CGFloat
    /// How wide the body is along the marker's side, and how deep away from it.
    var along: CGFloat
    var away: CGFloat
    /// How far the shoulders beside the arrow have filled in.
    var corners: CGFloat
    /// A quick share and a slow one. While they are apart, the far edge is stretched.
    var lead: CGFloat
    var follow: CGFloat

    static let none = PopoverShares(all: 0)
    static let whole = PopoverShares(all: 1)

    private init(all share: CGFloat) {
        (seen, words, along, away, corners, lead, follow) = (share, share, share, share, share, share, share)
    }

    /// How far inside its outline the content fades out, in points, so the edge never cuts a word as it passes. None once the
    /// shoulders have filled in.
    var softEdge: CGFloat { min(44 * max(1 - corners, 0), 18) }

    /// Whole in shape and words, and seen this much.
    static func faded(_ seen: CGFloat) -> PopoverShares {
        var shares = whole
        shares.seen = seen
        return shares
    }
}

/// Moves a comment's popover out of its marker and back: each share on a spring of its own, all stepped together once a
/// refresh. Turned round in the middle, every spring keeps its place and its speed.
@MainActor
final class PopoverMotion: NSObject {
    private struct Curve {
        let share: WritableKeyPath<PopoverShares, CGFloat>
        let open: (duration: Double, bounce: Double)
        let close: Double
        /// So near its end that what is left moves no edge by a fifth of a point, or no colour by a step.
        let still: CGFloat
        /// Arrives late, and later the thicker the popover's gel is.
        var isLate = false
    }

    private struct Spring {
        var velocity: CGFloat = 0
        var target: CGFloat
        var omega = 0.0
        var damping = 1.0
    }

    private static let curves: [Curve] = [
        Curve(share: \.seen, open: (0.04, 0), close: seenCloses, still: 0.004),
        Curve(share: \.words, open: (0.085, 0), close: 0.09, still: 0.004),
        Curve(share: \.along, open: (0.072, 0.2), close: 0.15, still: 0.001),
        Curve(share: \.away, open: (0.0675, 0.16), close: 0.15, still: 0.001),
        Curve(share: \.corners, open: (0.096, 0.24), close: 0.11, still: 0.004, isLate: true),
        Curve(share: \.lead, open: (0.07, 0), close: 0.13, still: 0.012),
        Curve(share: \.follow, open: (0.42, 0.32), close: 0.13, still: 0.012, isLate: true),
    ]
    private static let mostBounce = 0.6
    /// Within this it is gone, once closed: `seen` passes `goneBelow` a fifth after its spring's own time.
    static var closeTime: CFTimeInterval {
        let length = Settings.shared.motionUI.popoverLength
        return (length > 0 ? seenCloses * length : stillFade * Settings.shared.fadeScale) * 1.25
    }
    private static let seenCloses = 0.17
    /// How long a comment's popover takes to close as its marker leaves for a card, against another close.
    static let leavingPace = 0.35
    /// How soon after that close began the popover is too faint for a marker that flies across it to touch it.
    static var clearTime: CFTimeInterval { seenCloses * Settings.shared.motionUI.popoverLength * leavingPace * 0.64 }
    /// Seconds the fade takes that stands in for the motion with Reduce Motion on.
    private static let stillFade = 0.12
    private static let goneBelow: CGFloat = 0.004

    private(set) var shares: PopoverShares
    /// Open, or on its way there.
    private(set) var isOpen: Bool
    var isMoving: Bool { link != nil || timer != nil }

    private var way = Way.grows
    private let name: String
    private let apply: (PopoverShares) -> Void
    private var springs: [Spring]
    private var lastTick = 0.0
    private var link: ScreenLink?
    private var timer: Timer?
    private var completion: (() -> Void)?

    init(name: String, open: Bool = false, apply: @escaping (PopoverShares) -> Void) {
        self.name = name
        self.apply = apply
        isOpen = open
        shares = open ? .whole : .none
        springs = Self.curves.map { _ in Spring(target: open ? 1 : 0) }
    }

    /// What it does on its way: grows out of its marker and shrinks back into it, or only fades, whole.
    enum Way { case grows, fades }

    func open(_ way: Way = .grows, animated: Bool = true, completion: (() -> Void)? = nil) {
        send(open: true, way, pace: 1, animated: animated, completion)
    }

    /// `pace`: how many times as long as usual it takes.
    func close(_ way: Way = .grows, pace: Double = 1, animated: Bool = true, completion: (() -> Void)? = nil) {
        send(open: false, way, pace: pace, animated: animated, completion)
    }

    /// Stops where it is, without its completion.
    func stop() {
        stopTicking()
        completion = nil
    }

    private func send(open: Bool, _ way: Way, pace: Double, animated: Bool, _ completion: (() -> Void)?) {
        self.completion = completion
        isOpen = open
        let length = Settings.shared.motionUI.popoverLength * pace, fade = Self.stillFade * Settings.shared.fadeScale * pace
        // One that is turned round keeps to the way it is on, or its shape would jump.
        if !isMoving { self.way = length > 0 ? way : .fades }
        guard animated, self.way == .grows ? length > 0 : fade > 0 else { return finish() }
        if self.way == .grows { aim(open: open, length: length) } else { aimFade(open: open, over: fade) }
        guard !isMoving else { return }
        lastTick = CACurrentMediaTime()
        startTicking()
    }

    private func aim(open: Bool, length: Double) {
        for (index, curve) in Self.curves.enumerated() {
            (springs[index].omega, springs[index].damping) = Self.pull(curve, open: open, length: length)
            springs[index].target = open ? 1 : 0
        }
    }

    private static func pull(_ curve: Curve, open: Bool, length: Double) -> (omega: Double, damping: Double) {
        let ui = Settings.shared.data.ui
        guard open else { return (Tween.omega(settling: curve.close * length), 1) }
        let late = curve.isLate ? 1 + (ui.popoverThickness - 1) * 0.6 : 1, duration = curve.open.duration * length * late
        let bounce = min(max(curve.open.bounce * ui.popoverBounce, 0), mostBounce)
        return (bounce > 0 ? Tween.omega(swiftUI: duration) : Tween.omega(settling: duration), 1 - bounce)
    }

    /// The shares `elapsed` seconds into an opening from nothing, or into a close from whole. For a picture of a popover that
    /// is drawn from a clock.
    static func shares(open: Bool, after elapsed: Double, pace: Double = 1) -> PopoverShares {
        let length = Settings.shared.motionUI.popoverLength * pace, start: CGFloat = open ? 0 : 1, end = 1 - start
        guard length > 0 else {
            let share = min(max(elapsed / max(stillFade * Settings.shared.fadeScale * pace, 0.001), 0), 1)
            return .faded(open ? share : 1 - share)
        }
        guard elapsed > 0 else { return open ? .none : .whole }
        var shares = PopoverShares.none
        for curve in curves {
            let pull = pull(curve, open: open, length: length)
            let value = Tween.spring(value: start, velocity: 0, target: end, omega: pull.omega, damping: pull.damping, dt: elapsed).value
            shares[keyPath: curve.share] = abs(value - end) < curve.still && elapsed > length ? end : value
        }
        return shares
    }

    /// Only `seen` moves: the popover is whole from the first step to the last.
    private func aimFade(open: Bool, over duration: Double) {
        shares = .faded(shares.seen)
        for (index, curve) in Self.curves.enumerated() {
            let isSeen = curve.share == \.seen
            springs[index] = Spring(velocity: isSeen ? springs[index].velocity : 0, target: isSeen && !open ? 0 : 1, omega: Tween.omega(settling: duration))
        }
    }

    private func finish() {
        stopTicking()
        shares = isOpen ? .whole : .none
        for index in springs.indices { springs[index] = Spring(target: isOpen ? 1 : 0) }
        apply(shares)
        let done = completion
        completion = nil
        done?()
    }

    private func startTicking() {
        if !NSScreen.screens.isEmpty {
            link = ScreenLink(self, #selector(linkTick), name: name)
        } else {
            let timer = Timer(timeInterval: 1 / 60, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.tick() } }
            RunLoop.main.add(timer, forMode: .common)
            self.timer = timer
        }
    }

    private func stopTicking() {
        link?.invalidate()
        link = nil
        timer?.invalidate()
        timer = nil
    }

    @objc private func linkTick(_ link: CADisplayLink) { tick() }

    private func tick() {
        let now = CACurrentMediaTime(), elapsed = now - lastTick
        lastTick = now
        var settled = true
        for (index, curve) in Self.curves.enumerated() {
            let spring = springs[index]
            let step = Tween.spring(value: shares[keyPath: curve.share], velocity: spring.velocity, target: spring.target,
                                    omega: spring.omega, damping: spring.damping, dt: elapsed)
            shares[keyPath: curve.share] = step.value
            springs[index].velocity = step.velocity
            settled = settled && abs(step.value - spring.target) < curve.still && abs(step.velocity) < curve.still * spring.omega
        }
        let isGone = !isOpen && shares.seen < Self.goneBelow
        if settled || isGone { finish() } else { apply(shares) }
    }
}
