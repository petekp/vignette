import AppKit
import ScreenCaptureKit
import Vision

extension LivePacket {
    /// What an ask's picture is of, decided from the ink asked about and the windows on the screen
    /// when it is asked.
    enum Plan: Equatable {
        /// The ink is on one window, or with nil on none: that window alone, or the screen under the ink.
        case window(CGWindowID?)
        /// The ink is on several windows, or over a window above the menu bar: the part of the screen their frames
        /// cover, on the newest ink's display, as the person sees it. `windows` hold the ink, front to back. A window
        /// holding ink that picture does not show, under a window in front or past it, goes alone as well.
        case area(CGRect, windows: [CGWindowID], alone: [Alone])

        struct Alone: Equatable {
            let window: CGWindowID
            /// The ink asked about on the window, oldest first.
            let ink: [Mark.ID]
            /// Of `ink`: under a window in front, and past the area's picture.
            let covered: [Mark.ID]
            let outside: [Mark.ID]
        }
    }

    /// A mark asked about: its box in global top-left points, and the window it is on, if any.
    struct Asked: Equatable {
        let id: Mark.ID
        let box: CGRect
        let window: CGWindowID?
    }

    /// An app's window on the screen, as the window server lists it.
    struct Listed: Equatable {
        let id: CGWindowID
        let pid: pid_t
        let layer: Int
        /// In global top-left points.
        let frame: CGRect
    }

    /// A window in a picture of an area: its app, its title and its frame in global top-left points.
    struct Shown {
        let app: String?
        let title: String?
        let frame: CGRect
    }

    /// One window captured alone, with its pins drawn in, sized for the reader. `ink` is the ink asked about on it; on the screen, `covered` is under a
    /// window in front and `outside` is past the area's picture.
    struct Alone {
        let window: CGWindowID
        let app: String?
        let title: String?
        let picture: Data
        let ink: [Mark.ID]
        let covered: [Mark.ID]
        let outside: [Mark.ID]
    }

    /// How far round ink on no window an area reaches, in points.
    static let screenInkMargin: CGFloat = 64
    /// The least width and height at which a window of the ink's own app covers it: smaller ones,
    /// such as a sheet or a title bar's window, sit over their own window.
    static let ownAppCoverSize: CGFloat = 200

    /// Windows above this level, the menu bar's items', are over every app's windows: an open menu, or a
    /// tooltip.
    static let menuBarLevel = Int(CGWindowLevelForKey(.statusWindow))

    /// The picture for `asked`, oldest first, from `windows`, the app windows on the screen front to
    /// back, and `screens`, the displays' frames, all in global top-left points.
    ///
    /// Ink drawn over a window above the menu bar, such as an open menu, is pinned to the window under
    /// it, and a capture of that window alone leaves the menu out. So the picture is then of the screen
    /// as the person sees it, round the menu and the ink's windows. A window as large as a screen is left
    /// out, since it covers every window and so tells nothing about this ink.
    static func plan(for asked: [Asked], windows: [Listed], screens: [CGRect]) -> Plan {
        var holders: [CGWindowID?] = []
        for mark in asked where !holders.contains(mark.window) { holders.append(mark.window) }
        let over = windows.filter { window in
            window.layer > menuBarLevel && !screens.contains { window.frame.contains($0) } && asked.contains { $0.box.intersects(window.frame) }
        }
        guard holders.count > 1 || !over.isEmpty, let newest = asked.last else { return .window(holders.first ?? nil) }
        let order = Dictionary(windows.enumerated().map { ($1.id, $0) }, uniquingKeysWith: min)
        let screen = screens.first { $0.contains(CGPoint(x: newest.box.midX, y: newest.box.midY)) }
            ?? screens.first { $0.intersects(newest.box) }
        var area = CGRect.null
        for mark in asked {
            let frame = mark.window.flatMap { id in order[id].map { windows[$0].frame } }
            let part = frame ?? mark.box.insetBy(dx: -screenInkMargin, dy: -screenInkMargin)
            area = area.union(screen.map(part.intersection) ?? part)
        }
        for window in over { area = area.union(screen.map(window.frame.intersection) ?? window.frame) }
        guard !area.isNull else { return .window(newest.window) }
        func isCovered(_ mark: Asked) -> Bool {
            guard let id = mark.window, let index = order[id] else { return false }
            let owner = windows[index].pid
            return windows[..<index].contains { window in
                let isLarge = window.frame.width >= ownAppCoverSize && window.frame.height >= ownAppCoverSize
                return window.layer == 0 && (window.pid != owner || isLarge) && window.frame.intersects(mark.box)
            }
        }
        let alone = holders.compactMap { $0 }.compactMap { window -> Plan.Alone? in
            let ink = asked.filter { $0.window == window }
            let outside = ink.filter { !$0.box.intersects(area) }
            let covered = ink.filter { $0.box.intersects(area) && isCovered($0) }
            guard !outside.isEmpty || !covered.isEmpty else { return nil }
            return Plan.Alone(window: window, ink: ink.map(\.id), covered: covered.map(\.id), outside: outside.map(\.id))
        }
        let shown = holders.compactMap { $0 }.filter { id in order[id].map { windows[$0].frame.intersects(area) } ?? false }
            .sorted { (order[$0] ?? .max) < (order[$1] ?? .max) }
        return .area(area, windows: shown, alone: alone)
    }

    /// Of `windows`, the ones an area's picture shows: `holders`, the windows the ink is on, and a
    /// window above the menu bar over `ink`, such as an open menu. Vignette's own windows are never
    /// shown: its overlays would put the ink in twice, since the picture draws the ink in itself.
    /// Neither is one of `prompts`, macOS's own prompts.
    static func shownInArea(_ windows: [Listed], holders: Set<CGWindowID>, prompts: Set<CGWindowID>, ink: [CGRect],
                            own: pid_t) -> Set<CGWindowID> {
        Set(windows.filter { window in
            window.pid != own && (holders.contains(window.id) || (window.layer > menuBarLevel && !prompts.contains(window.id)
                && ink.contains { window.frame.intersects($0) }))
        }.map(\.id))
    }

    /// Of `windows`, the ones a picture of `window` alone shows over it: its own app's, above the menu bar's level, such as
    /// a tooltip or an open menu. One as large as a screen is left out, as in `plan`, and so are all of Vignette's own.
    static func idsOver(_ window: Listed, among windows: [Listed], screens: [CGRect], own: pid_t) -> [CGWindowID] {
        guard window.pid != own else { return [] }
        return windows.filter { other in
            other.pid == window.pid && other.layer > menuBarLevel && other.frame.intersects(window.frame)
                && !screens.contains { other.frame.contains($0) }
        }.map(\.id)
    }

    /// Of `ink`, all of it on no window, the marks on a floating panel or an alert, with no menu that is
    /// `shown` over it. A picture of the screen leaves the panel out and shows what is behind it. One as large as a screen tells nothing about
    /// where the ink is, as in `plan`.
    static func onPanels(_ ink: [Mark], windows: [Listed], shown: Set<CGWindowID>, screens: [CGRect], own: pid_t) -> Set<Mark.ID> {
        let smaller = windows.filter { window in !screens.contains { window.frame.contains($0) } }
        let panels = smaller.filter { window in
            let floats = window.layer > 0 && window.layer < Int(CGWindowLevelForKey(.dockWindow))
            return floats && window.pid != own && !shown.contains(window.id)
        }
        let menus = smaller.filter { $0.layer > menuBarLevel && shown.contains($0.id) }
        return Set(ink.filter { mark in
            guard let box = mark.askedExtent() else { return false }
            let point = CGPoint(x: box.midX, y: box.midY)
            return panels.contains { $0.frame.contains(point) } && !menus.contains { $0.frame.contains(point) }
        }.map(\.id))
    }

    /// The app windows on the screen, front to back, but Vignette's, the Dock's, the menu bar's and
    /// its items', macOS's own prompts, and the window server's own windows.
    @MainActor
    static func listedWindows() -> [Listed] {
        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        return listed(windows, own: ProcessInfo.processInfo.processIdentifier)
    }

    /// `listedWindows()` from `windows`, the window list's entries front to back.
    static func listed(_ windows: [[String: Any]], own: pid_t) -> [Listed] {
        windows.filter { !SystemPrompts.isPrompt($0) && !isWindowServers($0) }.compactMap { info in
            guard let id = info[kCGWindowNumber as String] as? CGWindowID,
                  let pid = info[kCGWindowOwnerPID as String] as? pid_t, pid != own,
                  let layer = info[kCGWindowLayer as String] as? Int, layer < Int(CGWindowLevelForKey(.dockWindow)) || layer > menuBarLevel,
                  (info[kCGWindowAlpha as String] as? Double ?? 1) > 0,
                  let frame = WindowList.bounds(info) else { return nil }
            return Listed(id: id, pid: pid, layer: layer, frame: frame)
        }
    }

    /// The window server draws the window list's entry itself, such as the recording indicator
    /// (`StatusIndicator`). That one is above every menu, and stays for about 4 s after any capture of
    /// the screen, live ink's own included (measured on macOS 27).
    private static func isWindowServers(_ info: [String: Any]) -> Bool {
        info[kCGWindowOwnerName as String] as? String == "Window Server"
    }
}

extension LivePacket.Listed {
    init(_ window: SCWindow) {
        self.init(id: window.windowID, pid: window.owningApplication?.processID ?? 0, layer: window.windowLayer, frame: window.frame)
    }
}
