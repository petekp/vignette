import CoreGraphics

/// The pins that grow out of their tips as they first show, from `ui.pinBloomFrom` of their size over `ui.pinBloomDuration`,
/// stepped by live ink's clock.
@MainActor
final class PinBlooms {
    /// Called after each step, to draw the pins again.
    var onStep: (() -> Void)?
    /// The new pins last shown, and those still growing.
    private var new: Set<Pin.ID> = []
    private var going: [Pin.ID: Tween] = [:]

    func show(_ new: Set<Pin.ID>) {
        for id in Array(going.keys) where !new.contains(id) { going.removeValue(forKey: id)?.stop() }
        let ui = Settings.shared.motionUI
        let from = CGFloat(min(max(ui.pinBloomFrom, 0), 1))
        for id in new.subtracting(self.new) where ui.pinBloomDuration > 0 && from < 1 {
            let bloom = Tween(initial: from, ticks: .inkClock) { [weak self] _ in self?.onStep?() }
            going[id] = bloom
            bloom.animate(to: 1, duration: ui.pinBloomDuration)
        }
        self.new = new
    }

    /// The share of its size `id` has grown to.
    func share(of id: Pin.ID) -> CGFloat { going[id].map { min(max($0.value, 0), 1) } ?? 1 }
}
