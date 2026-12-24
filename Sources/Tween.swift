import AppKit

/// Animates one value on a critically damped spring from wherever it is now, so a new target
/// mid-flight retargets instead of jumping. Used for window alpha, which NSAnimationContext
/// restarts from the model value. The spring keeps its velocity across retargets, so a reversal
/// mid-flight slows and turns instead of restarting from rest. Ticks come from the main screen's display link
/// (`ScreenLink`) or from live ink's clock (`Ticks`), so a 120 Hz display gets a step per refresh; a fixed
/// timer would step at 60 Hz on it.
@MainActor
final class Tween: NSObject {
    /// Where a spring's ticks come from.
    enum Ticks {
        /// A display link of its own.
        case screen
        /// The start of each refresh of live ink's clock (`InkClock.onTick`), before it draws any gel, so a step
        /// that moves a picture under a gel layer comes before the clock draws that layer in the same refresh.
        case inkClock
    }

    private(set) var value: CGFloat
    private let ticks: Ticks
    private var link: ScreenLink?
    private var onInkClock = false
    private var timer: Timer?   // only when no screen can provide a display link
    /// A critically damped spring: no overshoot, and `omega` sized so it settles within the duration.
    private var spring: (target: CGFloat, omega: Double, lastTick: CFTimeInterval)?
    private var velocity: CGFloat = 0
    private let apply: (CGFloat) -> Void
    private var completion: (() -> Void)?

    init(initial: CGFloat, ticks: Ticks = .screen, apply: @escaping (CGFloat) -> Void) {
        value = initial
        self.ticks = ticks
        self.apply = apply
    }

    /// The clock holds its tickers by owner and does not rest while it has one.
    isolated deinit {
        if onInkClock { InkClock.shared.onTick(self, nil) }
    }

    private func startTicking() {
        stopTicking()
        if !NSScreen.screens.isEmpty, ticks == .inkClock {
            onInkClock = true
            InkClock.shared.onTick(self) { [weak self] _ in self?.tick() }
        } else if !NSScreen.screens.isEmpty {
            link = ScreenLink(self, #selector(linkTick))
        } else {
            // Runs on the main run loop (added to it with .common below).
            timer = Timer.scheduledTimer(withTimeInterval: 1 / 60, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.tick() }
            }
            RunLoop.main.add(timer!, forMode: .common)
        }
    }

    private func stopTicking() {
        if onInkClock { InkClock.shared.onTick(self, nil) }
        onInkClock = false
        link?.invalidate(); link = nil
        timer?.invalidate(); timer = nil
    }

    @objc private func linkTick(_ link: CADisplayLink) { tick() }

    func animate(to target: CGFloat, duration: Double, completion: (() -> Void)? = nil) {
        self.completion = completion
        guard duration > 0, target != value else { set(target); completion?(); return }
        // A spring already ticking keeps its display link and its last tick: a gesture
        // retargets it at every input, and a link made anew each time fires its first tick at
        // an arbitrary part of the refresh, which read as uneven steps (measured: consecutive
        // steps of 33, 69, 40, and 65 pixels under a wheel that moved evenly).
        let lastTick = spring?.lastTick ?? CACurrentMediaTime()
        spring = (target, Self.omega(settling: duration), lastTick)
        if link == nil && timer == nil && !onInkClock { startTicking() }
    }

    func set(_ target: CGFloat) {
        stopTicking(); spring = nil
        velocity = 0
        value = target
        apply(target)
    }

    /// Stops where it is, without a tick and without its completion: what it animates has gone, so
    /// applying the value again would drive a view that is no longer on screen.
    func stop() {
        stopTicking(); spring = nil
        velocity = 0
        completion = nil
    }

    private func tick() {
        if let sp = spring { springTick(sp) }
    }

    private func springTick(_ sp: (target: CGFloat, omega: Double, lastTick: CFTimeInterval)) {
        let now = CACurrentMediaTime()
        let step = Tween.spring(value: value, velocity: velocity, target: sp.target, omega: sp.omega, dt: now - sp.lastTick)
        spring?.lastTick = now
        value = step.value
        velocity = step.velocity
        let settled = Self.settled(value: value, velocity: velocity, target: sp.target)
        if settled { value = sp.target; velocity = 0 }
        apply(value)
        if settled {
            stopTicking(); spring = nil
            let done = completion; completion = nil
            done?()
        }
    }

    /// Where a critically damped spring is `dt` after this point, in closed form. Stepping the
    /// acceleration instead multiplies the value by about (omega * dt)^2 when a tick is late, so a
    /// run loop that stalled for 50 ms threw the backdrop most of a screen past its target and it
    /// swept back into place; this lands where the spring really is, however late the tick, and a
    /// long stall simply finds it settled.
    nonisolated static func spring(value: CGFloat, velocity: CGFloat, target: CGFloat, omega: Double, dt: Double) -> (value: CGFloat, velocity: CGFloat) {
        guard dt > 0, omega > 0 else { return (value, velocity) }
        // Measured from the target, a critically damped spring is (offset + slope t) e^(-omega t).
        let offset = Double(value - target)
        let slope = Double(velocity) + omega * offset
        let decay = exp(-omega * dt)
        let next = (offset + slope * dt) * decay
        return (CGFloat(Double(target) + next), CGFloat((slope - omega * (offset + slope * dt)) * decay))
    }

    /// The same spring, given how long it takes to settle. A duration of 0 lands on the target at once.
    nonisolated static func spring(value: CGFloat, velocity: CGFloat, target: CGFloat, settling duration: Double, dt: Double) -> (value: CGFloat, velocity: CGFloat) {
        guard duration > 0 else { return (target, 0) }
        return spring(value: value, velocity: velocity, target: target, omega: omega(settling: duration), dt: dt)
    }

    /// The rate of a critically damped spring that settles in `duration`: its step response is within
    /// 1% of its target at omega * t = 6.6.
    nonisolated static func omega(settling duration: Double) -> Double { 6.6 / duration }

    /// The rate of SwiftUI's `spring(duration:bounce:)` with no bounce.
    nonisolated static func omega(swiftUI duration: Double) -> Double { 2 * .pi / duration }

    /// Close enough to `target`, and slow enough, that the next tick puts the value on it and stops.
    nonisolated static func settled(value: CGFloat, velocity: CGFloat, target: CGFloat) -> Bool {
        abs(value - target) < 0.001 && abs(velocity) < 0.01
    }
}
