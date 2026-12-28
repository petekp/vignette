import Foundation

/// macOS's permission to watch the keys and control other apps, as the macOS Vignette runs on shows it.
/// `on(_:)` is the one place that tells the versions of macOS apart.
struct AccessibilityPermission: Equatable {
    /// What System Settings calls it.
    let name: String

    static let current = on(ProcessInfo.processInfo.operatingSystemVersion)

    static func on(_ version: OperatingSystemVersion) -> AccessibilityPermission {
        switch (version.majorVersion, version.minorVersion) {
        case (...26, _): AccessibilityPermission(name: "Accessibility")
        case (27, ...2): AccessibilityPermission(name: "Device Control and Data Access")
        default: AccessibilityPermission(name: "System & App Protection Override")
        }
    }

    /// The title of a row that asks for it.
    var needed: String { name == "Accessibility" ? "Needs Accessibility permission" : "Needs \(name)" }
}
