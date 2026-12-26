import AppKit
import QuartzCore

/// Steps every sent pin that moves, in the air or folding back on a card, at the start of each refresh of live ink's
/// clock. Their gels are drawn in one GPU submission, since the main thread waits for each.
@MainActor
final class SentPinsClock {
    static let shared = SentPinsClock()

    private var steps: [ObjectIdentifier: (CFTimeInterval) -> [PinGel]] = [:]
    private var handOvers: [() -> Void] = []

    private init() {}

    /// Runs `step` for `owner` at each refresh, with the time that refresh shows, or stops with nil. It answers the
    /// gels it placed (`PinGel.place`), left for the clock to draw.
    func run(_ owner: AnyObject, _ step: ((CFTimeInterval) -> [PinGel])?) {
        steps[ObjectIdentifier(owner)] = step
        InkClock.shared.onTick(self, steps.isEmpty ? nil : { [weak self] in self?.tick($0) })
    }

    /// Runs `handOver` once this refresh's step is committed, so it can commit one copy of a pin before the other goes.
    func afterStep(_ handOver: @escaping () -> Void) { handOvers.append(handOver) }

    private func tick(_ now: CFTimeInterval) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        PinGel.draw(steps.values.flatMap { $0(now) })
        CATransaction.commit()
        let due = handOvers
        handOvers = []
        due.forEach { $0() }
    }
}
