import AppKit

/// Takes Return's repeats from the moment it sends or closes the comment field until the key comes up. By then
/// the app in front has the keys again, and the repeats would go into it.
@MainActor
final class LiveHeldReturn {
    private static let keyCodes: [CGKeyCode] = [36, 76]
    private var hotKey: (key: HotKey, modifiers: UInt32)?
    private var watch: Timer?

    /// The session never counts a Return that waited for the field, which `LiveKeyTap` took. The hardware does.
    private static var down: CGKeyCode? {
        keyCodes.first { CGEventSource.keyState(.combinedSessionState, key: $0) || CGEventSource.keyState(.hidSystemState, key: $0) }
    }

    /// Does nothing when Return is not down, as when the words were sent by voice.
    func swallow() {
        guard watch == nil, let keyCode = Self.down else { return }
        take(keyCode)
        watch = Timer.scheduledTimer(withTimeInterval: 0.02, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                if Self.down != nil { return self.take(keyCode) }
                self.watch?.invalidate()
                self.watch = nil
                self.hotKey = nil
            }
        }
    }

    /// The hotkey names the modifiers held with Return, which change when the chord is let go.
    private func take(_ keyCode: CGKeyCode) {
        let modifiers = HotKeySpec.carbonModifiers(NSEvent.modifierFlags.intersection([.command, .control, .option, .shift]))
        guard modifiers != hotKey?.modifiers else { return }
        hotKey = nil
        hotKey = (HotKey(keyCode: UInt32(keyCode), modifiers: modifiers, action: {}), modifiers)
    }
}
