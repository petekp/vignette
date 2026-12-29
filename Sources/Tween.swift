import AppKit

/// Animates one value on a spring from wherever it is now, critically damped unless it is given a bounce, so a new target
/// mid-flight retargets instead of jumping. NSAnimationContext would restart a window's
/// alpha from the model value. The spring keeps its velocity across retargets, so a reversal
/// mid-flight slows and turns instead of restarting from rest. Ticks come from the main screen's display link
/// (`ScreenLink`) or from live ink's clock (`Ticks`), so a 120 Hz display gets a step per refresh; a fixed
/// timer would step at 60 Hz on it.
@MainActor
final class Tween: NSObject {
    enum Ticks {
        case screen
        /// The start of each refresh of live ink's clock (`InkClock.onTick`), before it draws any gel, so a step
        /// that moves a picture under a gel layer comes before the clock draws that layer in the same refresh.
        case inkClock
    }

    private(set) var value: CGFloat
    private let ticks: Ticks
    private var link: ScreenLink?
    private var onInkClock = false
    private var timer: Timer?
    private var spring: (target: CGFloat, omega: Double, damping: Double, lastTick: CFTimeInterval?)?
    private var velocity: CGFloat = 0
    private let apply: (CGFloat) -> Void
    private var completion: (() -> Void)?
    private let name: String
    /// Counts the steps taken from live ink's clock, whose own count covers all it moves. A `ScreenLink` counts its own.
    private lazy var meter = FrameMeter(name, by: .refresh)

    /// The log names the tween's frames after the property or function that makes it.
    init(initial: CGFloat, ticks: Ticks = .screen, file: String = #fileID, function: String = #function, apply: @escaping (CGFloat) -> Void) {
        let type = file.split(separator: "/").last?.split(separator: ".").first ?? "", member = function.prefix { $0 != "(" }
        name = "\(type).\(member)"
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
            meter.use(screenRate: (NSScreen.main ?? NSScreen.screens.first)?.maximumFramesPerSecond ?? 60)
            InkClock.shared.onTick(self) { [weak self] time in
                self?.meter.add(time)
                self?.tick()
            }
        } else if !NSScreen.screens.isEmpty {
            link = ScreenLink(self, #selector(linkTick), name: name)
        } else {
            timer = Timer.scheduledTimer(withTimeInterval: 1 / 60, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.tick() }
            }
            RunLoop.main.add(timer!, forMode: .common)
        }
    }

    private func stopTicking() {
        if onInkClock {
            InkClock.shared.onTick(self, nil)
            meter.rest()
        }
        onInkClock = false
        link?.invalidate(); link = nil
        timer?.invalidate(); timer = nil
    }

    @objc private func linkTick(_ link: CADisplayLink) { tick() }

    /// `fromFirstTick`: the time starts at the first tick, so work after this call in its turn skips none of the motion.
    func animate(to target: CGFloat, duration: Double, fromFirstTick: Bool = false, completion: (() -> Void)? = nil) {
        animate(to: target, omega: duration > 0 ? Self.omega(settling: duration) : nil, damping: 1, fromFirstTick: fromFirstTick, completion: completion)
    }

    /// On SwiftUI's `spring(duration:bounce:)`, which passes its target by its bounce and comes back.
    func animate(to target: CGFloat, duration: Double, bounce: Double, completion: (() -> Void)? = nil) {
        animate(to: target, omega: duration > 0 ? Self.omega(swiftUI: duration) : nil, damping: 1 - bounce, fromFirstTick: false, completion: completion)
    }

    private func animate(to target: CGFloat, omega: Double?, damping: Double, fromFirstTick: Bool, completion: (() -> Void)?) {
        self.completion = completion
        guard let omega, target != value else { set(target); completion?(); return }
        // A spring already ticking keeps its display link and its last tick: a gesture
        // retargets it at every input, and a link made anew each time fires its first tick at
        // an arbitrary part of the refresh, which read as uneven steps.
        let lastTick = spring?.lastTick ?? (fromFirstTick ? nil : CACurrentMediaTime())
        spring = (target, omega, damping, lastTick)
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

    private func springTick(_ sp: (target: CGFloat, omega: Double, damping: Double, lastTick: CFTimeInterval?)) {
        let now = CACurrentMediaTime()
        spring?.lastTick = now
        guard let lastTick = sp.lastTick else { return }
        let step = Tween.spring(value: value, velocity: velocity, target: sp.target, omega: sp.omega, damping: sp.damping, dt: now - lastTick)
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

    /// Where a spring is `dt` after this point, in closed form, critically damped or with less `damping`, 0 to 1. Stepping the
    /// acceleration instead multiplies the value by about (omega * dt)^2 when a tick is late.
    /// The closed form lands where the spring really is, however late the tick, and a long stall simply
    /// finds it settled.
    nonisolated static func spring(value: CGFloat, velocity: CGFloat, target: CGFloat, omega: Double, damping: Double = 1, dt: Double) -> (value: CGFloat, velocity: CGFloat) {
        guard dt > 0, omega > 0 else { return (value, velocity) }
        let offset = Double(value - target)
        guard damping >= 1 else {
            // Measured from the target, it is (offset cos(turns t) + side sin(turns t)) e^(-fades t).
            let fades = damping * omega, turns = omega * (1 - damping * damping).squareRoot(), side = (Double(velocity) + fades * offset) / turns
            let decay = exp(-fades * dt), across = cos(turns * dt), along = sin(turns * dt)
            return (CGFloat(Double(target) + (offset * across + side * along) * decay),
                    CGFloat(((side * turns - fades * offset) * across - (offset * turns + fades * side) * along) * decay))
        }
        // Measured from the target, a critically damped spring is (offset + slope t) e^(-omega t).
        let slope = Double(velocity) + omega * offset
        let decay = exp(-omega * dt)
        let next = (offset + slope * dt) * decay
        return (CGFloat(Double(target) + next), CGFloat((slope - omega * (offset + slope * dt)) * decay))
    }

    nonisolated static func spring(value: CGFloat, velocity: CGFloat, target: CGFloat, settling duration: Double, dt: Double) -> (value: CGFloat, velocity: CGFloat) {
        guard duration > 0 else { return (target, 0) }
        return spring(value: value, velocity: velocity, target: target, omega: omega(settling: duration), dt: dt)
    }

    /// The rate of a critically damped spring that settles in `duration`: its step response is within
    /// 1% of its target at omega * t = 6.6.
    nonisolated static func omega(settling duration: Double) -> Double { 6.6 / duration }

    /// The rate of SwiftUI's `spring(duration:bounce:)` with no bounce.
    nonisolated static func omega(swiftUI duration: Double) -> Double { 2 * .pi / duration }

    nonisolated static func settled(value: CGFloat, velocity: CGFloat, target: CGFloat) -> Bool {
        abs(value - target) < 0.001 && abs(velocity) < 0.01
    }
}
