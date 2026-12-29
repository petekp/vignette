import AppKit
@preconcurrency import ApplicationServices

/// Fires when one modifier key (right Shift, say) is tapped twice in quick succession with nothing
/// else pressed in between. Modifier taps are invisible to Carbon hotkeys, so this watches key
/// events with NSEvent monitors. Without Accessibility macOS delivers no key presses to them. Where the
/// permission is optional (`KeyMonitors`), `KeyQuiet` stands in for the key presses.
/// `hold` fires as well when the last tap is kept down for `holdSeconds`.
@MainActor
final class ModifierTap {
    private let keyCode: UInt16
    private let flag: NSEvent.ModifierFlags
    private let taps: Int
    private let window: TimeInterval
    private let action: () -> Void
    private let hold: (() -> Void)?
    private let holdSeconds: TimeInterval
    private var monitors: KeyMonitors?
    private var count = 0
    private var last: TimeInterval = 0
    private var holdTimer: Timer?
    private var quiet: KeyQuiet?

    init(keyCode: UInt16, taps: Int = 2, window: TimeInterval = 0.4, holdSeconds: TimeInterval = 0.4,
         action: @escaping () -> Void, hold: (() -> Void)? = nil) {
        self.keyCode = keyCode
        self.taps = taps
        self.window = window
        self.holdSeconds = holdSeconds
        self.action = action
        self.hold = hold
        flag = Self.flag(forKeyCode: keyCode)
        monitors = KeyMonitors(tag: "hotkey", name: "modifier tap") { [weak self] in self?.install() ?? [] }
    }

    isolated deinit {
        holdTimer?.invalidate()
    }

    nonisolated static func flag(forKeyCode keyCode: UInt16) -> NSEvent.ModifierFlags {
        switch keyCode {
        case 56, 60: .shift
        case 55, 54: .command
        case 58, 61: .option
        default: .control
        }
    }

    nonisolated static func trusted(prompt: Bool) -> Bool {
        AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue(): prompt] as CFDictionary)
    }

    private func install() -> [Any?] {
        let hearsKeys = AccessibilityPermission.grant == .whole || !AccessibilityPermission.current.isOptional
        quiet = hearsKeys ? nil : KeyQuiet()
        let reset: (NSEvent) -> Void = { [weak self] _ in self?.count = 0; self?.holdTimer?.invalidate() }
        return KeyMonitors.flagsChanged { [weak self] in self?.flagsChanged($0) } + [
            GlobalEvents.shared.add(matching: [.keyDown, .leftMouseDown], handler: reset),
            NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown]) { reset($0); return $0 },
        ]
    }

    private func flagsChanged(_ event: NSEvent) {
        guard event.keyCode == keyCode else { count = 0; return }
        let mods = event.modifierFlags.intersection([.shift, .command, .option, .control])
        if !mods.contains(flag) { holdTimer?.invalidate(); return }
        guard mods == flag else { return }
        let now = event.timestamp
        let presses = KeyQuiet.presses
        let isNextTap = count > 0 && now - last < window && quiet?.continues(presses: presses) != false
        if isNextTap {
            count += 1
        } else {
            let sinceTap = ProcessInfo.processInfo.systemUptime - now
            let mayBegin = quiet?.begins(sincePress: KeyQuiet.secondsSincePress - sinceTap, presses: presses) != false
            count = mayBegin ? 1 : 0
        }
        last = now
        if count >= taps {
            count = 0
            action()
            guard let hold else { return }
            holdTimer?.invalidate()
            holdTimer = Timer.scheduledTimer(withTimeInterval: holdSeconds, repeats: false) { _ in
                MainActor.assumeIsolated { hold() }
            }
        }
    }
}
