import Foundation

/// Keeps the cards still while a sent comment's pins cross from their flight's panel to a card. The two windows can reach the display
/// refreshes apart, so on a card that moves the pins would show twice.
@MainActor
final class SentPinsHold {
    /// The longest a move waits, should the display stop meanwhile.
    private static let longest: TimeInterval = 0.5

    private var crossing: Set<String> = []
    private var waiting: [() -> Void] = []
    /// How many times the waiting moves were let go, so one wait's end does not cut the next one short.
    private var letsGo = 0

    /// A move of the cards waits.
    var isAwaited: Bool { !waiting.isEmpty }

    func isKept(by request: String) -> Bool { crossing.contains(request) }

    /// Whether the pins of the send `request` are crossing, or are about to.
    func set(_ request: String, crosses: Bool) {
        if crosses { crossing.insert(request) } else { crossing.remove(request) }
        if crossing.isEmpty { letGo() }
    }

    /// Runs `move` now, or once no pins cross.
    func whenClear(_ move: @escaping () -> Void) {
        guard !crossing.isEmpty else { return move() }
        waiting.append(move)
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.longest) { [weak self, letsGo] in
            if self?.letsGo == letsGo { self?.letGo() }
        }
    }

    private func letGo() {
        let moves = waiting
        waiting = []
        letsGo += 1
        moves.forEach { $0() }
    }
}
