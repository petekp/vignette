import AppKit
import ApplicationServices

/// macOS's permission to watch the keys and control other apps, as the macOS Vignette runs on shows it.
/// `on(_:)` is the one place that tells the versions of macOS apart.
struct AccessibilityPermission: Hashable {
    /// How much of the permission the person has given.
    enum Grant { case none, someApps, whole }

    /// What System Settings calls it.
    let name: String
    /// Whether the shortcut and live ink work without it, so it only adds to them (`AccessibilityExtras`).
    /// macOS then also offers to give it for some apps alone.
    let isOptional: Bool

    static let current = on(ProcessInfo.processInfo.operatingSystemVersion)

    static func on(_ version: OperatingSystemVersion) -> AccessibilityPermission {
        switch (version.majorVersion, version.minorVersion) {
        case (...26, _): AccessibilityPermission(name: "Accessibility", isOptional: false)
        case (27, ...2): AccessibilityPermission(name: "Device Control and Data Access", isOptional: false)
        default: AccessibilityPermission(name: "System & App Protection Override", isOptional: true)
        }
    }

    /// The title of a row that asks for it.
    var needed: String { name == "Accessibility" ? "Needs Accessibility permission" : "Needs \(name)" }

    /// macOS trusts an app given only some apps as it does one given everything. Only the second may
    /// read the Dock's windows.
    @MainActor static var grant: Grant {
        guard ModifierTap.trusted(prompt: false) else { return .none }
        return current.isOptional && dockIsRefused ? .someApps : .whole
    }

    /// Any other failure, such as a Dock that is restarting, says nothing about the permission.
    private static var dockIsRefused: Bool {
        guard let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first else { return false }
        let element = AXUIElementCreateApplication(dock.processIdentifier)
        AXUIElementSetMessagingTimeout(element, dockTimeout)
        var windows: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, kAXWindowsAttribute as CFString, &windows) == .apiDisabled
    }

    /// Setup and Settings ask on the main thread, so a Dock that hangs holds them no longer than this.
    private static let dockTimeout: Float = 0.1
}
