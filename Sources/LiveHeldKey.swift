import AppKit

/// Takes the repeats of the key that sent, closed or deleted a comment until it comes up. By then the app in front has the keys
/// again, and the repeats would go into it.
@MainActor
final class LiveHeldKey {
    static let returns: [CGKeyCode] = [36, 76]
    static let space: [CGKeyCode] = [49]
    private var hotKey: (key: HotKey, modifiers: UInt32)?
    private var watch: Timer?

    /// The session never counts a key that waited for the field, which `LiveKeyTap` took. The hardware does.
    private static func down(of keys: [CGKeyCode]) -> CGKeyCode? {
        keys.first { CGEventSource.keyState(.combinedSessionState, key: $0) || CGEventSource.keyState(.hidSystemState, key: $0) }
    }

    /// Does nothing when none of `keys` is down, as when the words were sent by voice.
    func swallow(_ keys: [CGKeyCode]) {
        guard watch == nil, let keyCode = Self.down(of: keys) else { return }
        take(keyCode)
        watch = Timer.scheduledTimer(withTimeInterval: 0.02, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                if Self.down(of: [keyCode]) != nil { return self.take(keyCode) }
                self.watch?.invalidate()
                self.watch = nil
                self.hotKey = nil
            }
        }
    }

    /// The hotkey names the modifiers held with the key, which change when the chord is let go.
    private func take(_ keyCode: CGKeyCode) {
        let modifiers = HotKeySpec.carbonModifiers(NSEvent.modifierFlags.intersection([.command, .control, .option, .shift]))
        guard modifiers != hotKey?.modifiers else { return }
        hotKey = nil
        hotKey = (HotKey(keyCode: UInt32(keyCode), modifiers: modifiers, action: {}), modifiers)
    }
}
