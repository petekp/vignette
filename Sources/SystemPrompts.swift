import AppKit

/// macOS's own prompts: a privacy question such as macOS 15's "bypass the system private window
/// picker", the Accessibility alert, a password panel, Gatekeeper's question. Each is a window of a
/// process of macOS's own, which comes up over the app the person is in.
enum SystemPrompts {
    /// The processes that own them, as the window list names them. Owner names need no Screen
    /// Recording permission.
    static let owners: Set<String> = ["UserNotificationCenter", "universalAccessAuthWarn", "SecurityAgent", "CoreServicesUIAgent"]

    static func isPrompt(_ info: [String: Any]) -> Bool {
        (info[kCGWindowOwnerName as String] as? String).map(owners.contains) ?? false
    }

    /// One is on the screen, or its process holds the keys.
    static var areUp: Bool { !windowIDs().isEmpty || isPromptApp(NSWorkspace.shared.frontmostApplication) }

    static func isPromptApp(_ app: NSRunningApplication?) -> Bool {
        app?.executableURL.map { owners.contains($0.lastPathComponent) } ?? false
    }

    static func windowIDs() -> Set<CGWindowID> {
        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
        return Set(windows.filter(isPrompt).compactMap { $0[kCGWindowNumber as String] as? CGWindowID })
    }
}
