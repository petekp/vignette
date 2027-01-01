import AppKit

// MARK: Windows an app opens over its own

extension LiveWindows {
    /// Gives way to the sheets, lists and other windows `window`'s app has over it. macOS keeps a sheet, a child window and a
    /// popover in one order with their window, so the overlay lies over all of them or behind them all. So
    /// the marks are cut out where one lies, and an open comment or a reply that one touches goes out of sight. A menu
    /// is over the overlay by itself, and only hides those two. `above` are the windows over `window`, front to back, and
    /// `infos` their entries in the window list. `wasBehind`: the overlay was behind its window until just now.
    func giveWay(_ window: Tracked, above: [CGWindowID], infos: [[String: Any]], now: CFTimeInterval, wasBehind: Bool = false) {
        guard window.host == nil else { return }
        let marks = window.overlay.marks
        let mine = window.lift == nil ? above.lastIndex(of: CGWindowID(window.overlay.windowNumber)) : nil
        let under = mine.map { Array(above[($0 + 1)...]) } ?? above
        let hasPopover = marks.holdsPopover
        let own = infos.filter {
            $0[kCGWindowOwnerPID as String] as? pid_t == window.pid && ($0[kCGWindowAlpha as String] as? Double ?? 1) > 0
        }
        func frames(at level: Int, among ids: [CGWindowID]) -> [CGRect] {
            own.filter { $0[kCGWindowLayer as String] as? Int == level && ($0[kCGWindowNumber as String] as? CGWindowID).map(ids.contains) == true }
                .compactMap(WindowList.bounds).filter(WindowList.canCover)
        }
        let opened = frames(at: NSWindow.Level.normal.rawValue, among: under)
        window.overlay.cut(out: opened)
        guard hasPopover else { return }
        // Lifted, the overlay is over the app's other windows too, which are not known from its sheets then.
        let isSettled = window.lift == nil || window.lift?.cause == .clear
        let menus = frames(at: NSWindow.Level.popUpMenu.rawValue, among: above)
        // The app put its window over the overlay along with the sheet. The two come back over it faded out already.
        let isBehind = wasBehind || (window.lift == nil && mine == nil)
        let over = HangingPopover.Over(frames: menus + (window.lift == nil ? opened : []), isUnsure: !isSettled, wasInFront: isBehind)
        marks.hidePopovers(under: over, now: now)
    }

    /// The same as the windows lie now, once the overlay changed its place among them.
    func giveWay(_ window: Tracked, now: CFTimeInterval, wasBehind: Bool = false) {
        let infos = WindowList.above(window.id, in: windowList())
        giveWay(window, above: infos.compactMap(WindowList.id), infos: infos, now: now, wasBehind: wasBehind)
    }
}
