import CoreGraphics

/// How far each marker is on its way up, 0 to 1, for one of the reasons it rises, stepped by live ink's clock.
@MainActor
final class PinRises {
    private let move: (_ share: Tween, _ isUp: Bool, _ done: @escaping () -> Void) -> Void
    private(set) var going: [Pin.ID: (share: Tween, isUp: Bool)] = [:]
    /// Called after each step, to draw the markers again.
    var onStep: (() -> Void)?

    private init(_ move: @escaping (_ share: Tween, _ isUp: Bool, _ done: @escaping () -> Void) -> Void) { self.move = move }

    /// For the pointer or a selection.
    static func toPointer() -> PinRises {
        PinRises { share, isUp, done in share.animate(to: isUp ? 1 : 0, duration: 0.25 * Settings.shared.fadeScale, completion: done) }
    }

    /// For a hand that moves the marker. It comes up past its height a little, and settles as the hand lets go.
    static func inHand() -> PinRises {
        PinRises { share, isUp, done in
            share.animate(to: isUp ? 1 : 0, duration: (isUp ? 0.34 : 0.3) * Settings.shared.motionScale, bounce: isUp ? 0.25 : 0.12, completion: done)
        }
    }

    func raise(_ ids: Set<Pin.ID>) {
        for id in ids.union(going.keys) where going[id]?.isUp ?? false != ids.contains(id) {
            let isUp = ids.contains(id)
            let share = going[id]?.share ?? Tween(initial: 0, ticks: .inkClock) { [weak self] _ in self?.onStep?() }
            going[id] = (share, isUp)
            move(share, isUp) { [weak self] in
                if !isUp { self?.going[id] = nil }
            }
        }
    }

    func share(of id: Pin.ID) -> CGFloat { going[id]?.share.value ?? 0 }
}
