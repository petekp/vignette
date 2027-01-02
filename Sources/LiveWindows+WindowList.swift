import AppKit

/// What live ink reads the window list with.
struct WindowReader {
    var onScreen: () -> [[String: Any]] = WindowList.onScreen
    var describe: ([CGWindowID]) -> [[String: Any]] = WindowList.describe
    var isOnASpace: (CGWindowID) -> Bool? = WindowList.isOnASpace
    var isNamedByItsApp: @Sendable (CGWindowID, pid_t) -> Bool? = WindowAccessibility.isNamed
}

/// The window list, and what its entries say.
enum WindowList {
    /// The entries of the windows on the screen, front to back, without the desktop's.
    static func onScreen() -> [[String: Any]] {
        CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
    }

    /// Whether `id` shows on this Space or another one. Nil when macOS does not say.
    static func isOnASpace(_ id: CGWindowID) -> Bool? {
        NSWindow.windowNumbers(options: [.allApplications, .allSpaces])?.contains(NSNumber(value: id))
    }

    static func id(_ info: [String: Any]) -> CGWindowID? { info[kCGWindowNumber as String] as? CGWindowID }

    /// Of `windows`, front to back, the ones in front of `id`: all of them when it is not there.
    static func above(_ id: CGWindowID, in windows: [[String: Any]]) -> [[String: Any]] {
        Array(windows.prefix { self.id($0) != id })
    }

    /// The window list's entries for `ids`. The array holds the ids themselves, not numbers.
    static func describe(_ ids: [CGWindowID]) -> [[String: Any]] {
        guard !ids.isEmpty else { return [] }
        var values = ids.map { UnsafeRawPointer(bitPattern: UInt($0)) }
        guard let array = CFArrayCreate(nil, &values, values.count, nil) else { return [] }
        return CGWindowListCreateDescriptionFromArray(array) as? [[String: Any]] ?? []
    }

    static func bounds(_ info: [String: Any]) -> CGRect? {
        (info[kCGWindowBounds as String] as? NSDictionary).flatMap { CGRect(dictionaryRepresentation: $0) }
    }

    /// Whether a window with this frame is taken to cover what is behind it. The small one macOS puts over a titled
    /// window's title bar is not.
    static func canCover(_ frame: CGRect) -> Bool { frame.width > 40 && frame.height > 40 }

    /// The app's frontmost window on the screen, past the small one macOS 15 puts over a titled
    /// window's title bar.
    static func front(of pid: pid_t) -> CGWindowID? {
        front(of: pid, in: CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? [])
    }

    /// `front(of:)` in `infos`, the on-screen window list's entries front to back.
    static func front(of pid: pid_t, in infos: [[String: Any]]) -> CGWindowID? {
        let front = infos.first {
            ($0[kCGWindowOwnerPID as String] as? pid_t) == pid && ($0[kCGWindowLayer as String] as? Int) == 0
                && (bounds($0).map { $0.width > 60 && $0.height > 60 } ?? false)
        }
        return front?[kCGWindowNumber as String] as? CGWindowID
    }
}
