import AppKit

/// Accessibility calls on another app. Each blocks on that app.
enum WindowAccessibility {
    /// The app to read, the one way live ink gets one. Nil without the whole permission: given for some apps
    /// alone, macOS can ask the person about a read, in an alert over their comment.
    static func app(_ pid: pid_t, timeout: Float = 0.25) -> AXUIElement? {
        guard AccessibilityPermission.grant == .whole else { return nil }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, timeout)
        return app
    }

    static func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
    }

    /// `_AXUIElementGetWindow`, which every window manager uses to match an element to the window
    /// list. Private, so looked up rather than linked.
    private static let getWindow: (@convention(c) (AXUIElement, UnsafeMutablePointer<CGWindowID>) -> AXError)? = {
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "_AXUIElementGetWindow") else { return nil }
        return unsafeBitCast(symbol, to: (@convention(c) (AXUIElement, UnsafeMutablePointer<CGWindowID>) -> AXError).self)
    }()

    static func windowID(_ window: AXUIElement) -> CGWindowID? {
        var id: CGWindowID = 0
        guard let getWindow, getWindow(window, &id) == .success else { return nil }
        return id
    }

    /// Raises the window `id` in its app, out of the Dock too. An app lists only its windows on the Space the person sees,
    /// so `known` is the element found while it was there. False when the app did not, or without the permission.
    static func raise(_ id: CGWindowID, of pid: pid_t, known: AXUIElement?) -> Bool {
        guard let app = Self.app(pid) else { return false }
        let listed = attribute(app, kAXWindowsAttribute) as? [AXUIElement] ?? []
        guard let window = listed.first(where: { windowID($0) == id }) ?? known else { return false }
        if attribute(window, kAXMinimizedAttribute) as? Bool == true {
            AXUIElementSetAttributeValue(window, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
        }
        AXUIElementSetAttributeValue(window, kAXMainAttribute as CFString, kCFBooleanTrue)
        return AXUIElementPerformAction(window, kAXRaiseAction as CFString) == .success
    }

    /// Whether the app names the window `id` among its own, as it does one in the Dock. Nil when it did not answer for each
    /// of them, or without the permission.
    static func isNamed(_ id: CGWindowID, by pid: pid_t) -> Bool? {
        guard let app = Self.app(pid), let windows = attribute(app, kAXWindowsAttribute) as? [AXUIElement] else { return nil }
        let named = windows.map(windowID)
        return named.contains(id) ? true : named.contains(nil) ? nil : false
    }

    static func isElectron(pid: pid_t) -> Bool {
        guard let bundle = NSRunningApplication(processIdentifier: pid)?.bundleURL else { return false }
        return FileManager.default.fileExists(atPath: bundle.appendingPathComponent("Contents/Frameworks/Electron Framework.framework").path)
    }

    /// An Electron app builds its page's tree only when asked, and keeps it until it quits, at a cost
    /// in memory and CPU. The note's URL and the page an answer keeps to come from that tree, so the
    /// app is asked when a mark lands at `point`, in global top-left points, where it has no page yet.
    /// No other app is. False when it could not tell, without the permission, so a later mark asks again.
    @discardableResult
    static func requestTree(pid: pid_t, at point: CGPoint) -> Bool {
        guard let app = Self.app(pid) else { return false }
        guard isElectron(pid: pid) else { return true }
        var hit: AXUIElement?
        if AXUIElementCopyElementAtPosition(app, Float(point.x), Float(point.y), &hit) != .success { hit = nil }
        if let hit {
            AXUIElementSetMessagingTimeout(hit, 0.25)
            guard !isInWebArea(hit) else { return true }
        }
        AXUIElementSetAttributeValue(app, "AXManualAccessibility" as CFString, kCFBooleanTrue)
        let name = NSRunningApplication(processIdentifier: pid)?.bundleURL?.deletingPathExtension().lastPathComponent ?? "?"
        Log.write("[live-ink] accessibility tree requested app=\(name)")
        return true
    }

    private static func isInWebArea(_ element: AXUIElement) -> Bool {
        var current: AXUIElement? = element
        for _ in 0..<40 {
            guard let element = current else { return false }
            if attribute(element, kAXRoleAttribute) as? String == "AXWebArea" { return true }
            current = attribute(element, kAXParentAttribute).map { $0 as! AXUIElement }
        }
        return false
    }
}
