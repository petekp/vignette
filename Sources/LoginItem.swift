import Foundation
import ServiceManagement

/// Launch at login through `SMAppService`, behind the `launchAtLogin` setting. macOS keeps the
/// registration itself (System Settings > General > Login Items), so the app only reconciles:
/// the setting says what the user wants, `status` says what macOS has.
enum LoginItem {
    static var status: String {
        switch SMAppService.mainApp.status {
        case .enabled: return "enabled"
        case .notRegistered: return "notRegistered"
        case .requiresApproval: return "requiresApproval"
        case .notFound: return "notFound"
        @unknown default: return "unknown"
        }
    }

    /// Whether macOS has the login item, approved or still waiting for approval.
    static var isRegistered: Bool { [.enabled, .requiresApproval].contains(SMAppService.mainApp.status) }

    /// The app's path when it last registered, in the app's own defaults rather than settings.json,
    /// since a registration belongs to this Mac and this copy.
    private static let registeredPathKey = "loginItemRegisteredPath"

    /// Whether the person took the login item out in System Settings: macOS no longer has it, and
    /// this copy is where it was when it registered. A copy that moved lost it without anyone asking.
    /// Removed with "−" under Open at Login, the status reads `.notFound` (measured on macOS 15).
    static var removedByPerson: Bool {
        [.notRegistered, .notFound].contains(SMAppService.mainApp.status)
            && Identity.defaults.string(forKey: registeredPathKey) == Bundle.main.bundleURL.path
    }

    /// Registers or unregisters, logging one `[login]` line. Skips the call when macOS already
    /// agrees, so a launch with the setting on does not re-register every time.
    /// A test launch changes nothing: macOS would open a registered copy at login without
    /// `VIGNETTE_SETTINGS`, on the person's own settings file, and a copy with the person's bundle id
    /// shares their registration.
    static func apply(_ enabled: Bool) {
        guard !Launch.isTest else {
            Log.write("[login] test launch: left alone status=\(status)")
            return
        }
        let current = SMAppService.mainApp.status
        // Also for a registration made before the path was kept.
        if current == .enabled { Identity.defaults.set(Bundle.main.bundleURL.path, forKey: registeredPathKey) }
        do {
            if enabled, current != .enabled {
                try SMAppService.mainApp.register()
                Identity.defaults.set(Bundle.main.bundleURL.path, forKey: registeredPathKey)
                Log.write("[login] registered status=\(status)")
            } else if !enabled, current != .notRegistered, current != .notFound {
                try SMAppService.mainApp.unregister()
                Identity.defaults.removeObject(forKey: registeredPathKey)
                Log.write("[login] unregistered status=\(status)")
            }
        } catch {
            Log.write("[login] error \(enabled ? "register" : "unregister") failed: \(error.localizedDescription) status=\(status)")
        }
    }
}
