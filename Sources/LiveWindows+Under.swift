import AppKit

extension LiveWindows {
    /// An app's window, from the window list.
    struct Target {
        let id: CGWindowID
        let pid: pid_t
        let app: String?
        /// In global top-left points.
        let frame: CGRect
        /// Not in the Dock, on another Space or hidden with its app.
        var onScreen = true
    }

    /// The window under `point` in `windows`, the window list's entries, when it is one marks can be pinned to.
    func target(under point: CGPoint, among windows: [[String: Any]] = WindowList.onScreen()) -> Target? {
        Self.window(under: point, among: windows)
    }

    /// The window `id`, while it has marks or is on screen.
    func target(id: CGWindowID) -> Target? { existing(id: id).flatMap { windows[id] != nil || $0.onScreen ? $0 : nil } }

    /// The window `id` until it closes, out of sight too.
    func existing(id: CGWindowID) -> Target? {
        if let window = windows[id] { return Target(id: id, pid: window.pid, app: window.app, frame: window.frame, onScreen: window.onScreen) }
        guard let info = WindowList.describe([id]).first, let pid = info[kCGWindowOwnerPID as String] as? pid_t,
              let frame = WindowList.bounds(info) else { return nil }
        return Target(id: id, pid: pid, app: info[kCGWindowOwnerName as String] as? String, frame: frame,
                      onScreen: info[kCGWindowIsOnscreen as String] as? Bool ?? false)
    }

    /// Makes an overlay ahead for the next window that gets a mark, if `isWanted` once `wait` has passed.
    func readySpare(after wait: TimeInterval, if isWanted: @escaping @MainActor () -> Bool) {
        DispatchQueue.main.asyncAfter(deadline: .now() + wait) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.spare == nil, isWanted() else { return }
                self.spare = WindowOverlay()
            }
        }
    }

    func takeSpare() -> WindowOverlay {
        defer { spare = nil }
        return spare ?? WindowOverlay()
    }

    func dropSpare() {
        spare?.close()
        spare = nil
    }

    /// The topmost window under `point`, in global top-left points, below the Dock, whose window
    /// covers the screen. Of Vignette's windows, only its titled ones count (`titledWindows`). With
    /// `ordinary`, nil unless it is an app's ordinary window, or one of Vignette's titled windows at
    /// most at the floating level: a panel or an alert over one comes and goes, so marks never
    /// go on it.
    static func window(under point: CGPoint, ordinary: Bool = true, among windows: [[String: Any]] = WindowList.onScreen()) -> Target? {
        window(under: point, in: windows, own: ProcessInfo.processInfo.processIdentifier,
               ownTitled: Set(titledWindows().map { CGWindowID($0.windowNumber) }), ordinary: ordinary)
    }

    /// The windows whose marks show at `point`, in global top-left points: the topmost window there and
    /// those in front of it, since a teardrop can hang past its window's edge.
    static func windows(showingAt point: CGPoint) -> Set<CGWindowID> {
        windows(showingAt: point, in: WindowList.onScreen(), own: ProcessInfo.processInfo.processIdentifier,
                ownTitled: Set(titledWindows().map { CGWindowID($0.windowNumber) }))
    }

    /// Vignette's titled windows on the screen: Settings, setup, the tweaks and the labs, and an alert.
    /// Marks go on them as on any app's window. Its other windows, such as the overlays and the note,
    /// never take marks.
    static func titledWindows() -> [NSWindow] {
        NSApp.windows.filter { $0.isVisible && $0.styleMask.contains(.titled) }
    }

    /// `window(under:ordinary:)` in `windows`, the window list's entries front to back, where `own` is
    /// Vignette's pid and `ownTitled` its titled windows. A prompt of macOS's own is passed over: it
    /// covers the window the person pointed at until it is answered.
    nonisolated static func window(under point: CGPoint, in windows: [[String: Any]], own: pid_t, ownTitled: Set<CGWindowID> = [],
                                   ordinary: Bool) -> Target? {
        for info in windows {
            guard let (target, level) = covering(info, own: own, ownTitled: ownTitled), target.frame.contains(point) else { continue }
            guard level == 0 || !ordinary || (target.pid == own && level <= Int(CGWindowLevelForKey(.floatingWindow))) else { return nil }
            return target
        }
        return nil
    }

    /// `windows(showingAt:)` in `windows`, as `window(under:in:)` reads them. A panel there hides
    /// what is under it, as an ordinary window does.
    nonisolated static func windows(showingAt point: CGPoint, in windows: [[String: Any]], own: pid_t,
                                    ownTitled: Set<CGWindowID> = []) -> Set<CGWindowID> {
        var showing = Set<CGWindowID>()
        for info in windows {
            guard let (target, _) = covering(info, own: own, ownTitled: ownTitled) else { continue }
            showing.insert(target.id)
            if target.frame.contains(point) { break }
        }
        return showing
    }

    /// The window and its level, when it is one that covers what is behind it for the person.
    nonisolated static func covering(_ info: [String: Any], own: pid_t, ownTitled: Set<CGWindowID>) -> (Target, level: Int)? {
        guard !SystemPrompts.isPrompt(info), let id = info[kCGWindowNumber as String] as? CGWindowID,
              let pid = info[kCGWindowOwnerPID as String] as? pid_t, pid != own || ownTitled.contains(id),
              let level = info[kCGWindowLayer as String] as? Int, level < Int(CGWindowLevelForKey(.dockWindow)),
              (info[kCGWindowAlpha as String] as? Double ?? 1) > 0,
              let frame = WindowList.bounds(info), WindowList.canCover(frame) else { return nil }
        return (Target(id: id, pid: pid, app: info[kCGWindowOwnerName as String] as? String, frame: frame), level)
    }
}
