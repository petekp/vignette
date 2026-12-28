import AppKit

/// Says when macOS starts a screenshot of an area or a window, while a veil is up. The veil would darken the picture of
/// an area, and macOS 15's window picker would take the veil for the window under the pointer.
///
/// The person's own shortcut is heard as its key goes down, about 60 ms before macOS shows anything (measured on macOS
/// 15 in a VM). The Screenshot app opened another way presses none: then macOS's process for it starting says so,
/// unless it still runs from a screenshot shortly before. Neither AppKit's monitors nor a workspace notice tells of
/// either.
@MainActor
final class LiveVeilScreenshotWatch {
    private var tap: LiveListeningTap?
    private var processes: NSKeyValueObservation?
    private static let process = "com.apple.screencaptureui"

    init(started: @escaping @MainActor () -> Void) {
        let shortcuts = MacScreenshotShortcut.withAPicker()
        if CGPreflightListenEventAccess() {
            tap = LiveListeningTap.start(tag: "live-ink", for: [.keyDown]) { event in
                if shortcuts.contains(where: { $0.isPressed(by: event) }) { started() }
            }
        }
        processes = Self.pickerStarting(started)
    }

    /// Hears only macOS's process for a screenshot starting, until the answer goes.
    static func pickerStarting(_ started: @escaping @MainActor () -> Void) -> NSKeyValueObservation {
        NSWorkspace.shared.observe(\.runningApplications, options: .new) { _, change in
            let hasStarted = change.kind == .insertion && change.newValue?.contains { $0.bundleIdentifier == process } == true
            guard hasStarted else { return }
            EventTapThread.onMain { started() }
        }
    }
}

/// One of macOS's own screenshot shortcuts, as Keyboard settings keeps it.
struct MacScreenshotShortcut: Equatable {
    let keyCode: UInt16
    let modifiers: NSEvent.ModifierFlags

    private static let modifierKeys: NSEvent.ModifierFlags = [.command, .shift, .control, .option]

    /// A selection saved as a file, a selection copied, and the Screenshot app, by macOS's number for each, with the
    /// shortcut it has until the person changes it. A picture of the whole screen has no picker.
    private static let standard: [String: MacScreenshotShortcut] = [
        "30": MacScreenshotShortcut(keyCode: 21, modifiers: [.command, .shift]),
        "31": MacScreenshotShortcut(keyCode: 21, modifiers: [.command, .shift, .control]),
        "184": MacScreenshotShortcut(keyCode: 23, modifiers: [.command, .shift]),
    ]

    static func withAPicker() -> [MacScreenshotShortcut] {
        let saved = CFPreferencesCopyAppValue("AppleSymbolicHotKeys" as CFString, "com.apple.symbolichotkeys" as CFString)
        return withAPicker(saved: saved as? [String: Any] ?? [:])
    }

    /// `saved` has only the shortcuts the person changed or turned off.
    static func withAPicker(saved: [String: Any]) -> [MacScreenshotShortcut] {
        standard.compactMap { number, standard in
            guard let entry = saved[number] as? [String: Any] else { return standard }
            guard (entry["enabled"] as? NSNumber)?.boolValue != false else { return nil }
            let value = entry["value"] as? [String: Any]
            guard let parameters = value?["parameters"] as? [Int], parameters.count == 3 else { return standard }
            return MacScreenshotShortcut(keyCode: UInt16(truncatingIfNeeded: parameters[1]),
                                         modifiers: NSEvent.ModifierFlags(rawValue: UInt(truncatingIfNeeded: parameters[2])).intersection(modifierKeys))
        }
    }

    func isPressed(by event: NSEvent) -> Bool {
        event.keyCode == keyCode && event.modifierFlags.intersection(Self.modifierKeys) == modifiers
    }
}
