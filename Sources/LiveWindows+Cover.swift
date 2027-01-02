import AppKit

// MARK: Marks the person cannot see

extension LiveWindows {
    /// How often it is looked at which of the drafts other windows cover.
    static let coverLook = leastRest
    /// Less of a teardrop than this, both ways in points, cannot be made out.
    private nonisolated static let leastSeen: CGFloat = 4

    /// Looks at which of the `drafts` have nothing to be seen of them, neither the teardrop nor the box: all of it is under
    /// other windows, its app's sheets and lists among them, or past the edge of what the person sees of the screens.
    func lookForCovered() {
        lastCoverLook = CACurrentMediaTime()
        let ids = drafts?() ?? []
        covered = []
        guard !ids.isEmpty else { return }
        let list = windowList()
        for window in windows.values where window.onScreen {
            let pins = window.pins.filter { ids.contains($0.mark.id) }
            guard !pins.isEmpty else { continue }
            let covers = hiding(window, in: list).map(\.target.frame) + window.overlay.cuts, screens = Self.visible(for: window.frame)
            for pin in pins {
                guard let parts = Self.parts(of: pin.drawn, on: window),
                      !parts.contains(where: { Self.isSeen($0, past: covers, on: screens) }) else { continue }
                covered.insert(pin.mark.id)
            }
        }
    }

    /// What hides a mark.
    struct Cover {
        /// Such as "behind Notes".
        let words: String
        /// It still hides the mark once the mark's window is in front of every other app's: a floating panel, or a sheet.
        let stays: Bool
    }

    /// What hides the pin from the person at `place`, in points from its window's top left, or at its own. `list` is the window list.
    func cover(of id: Mark.ID, at place: Pin.Place? = nil, in list: [[String: Any]]) -> Cover? {
        guard var (mark, window) = placed(id), window.onScreen else { return nil }
        if let place { mark.put(at: place, markStyle: Settings.shared.data.ui.markStyle) }
        guard let parts = Self.parts(of: mark, on: window) else { return nil }
        let covers = hiding(window, in: list), cuts = window.overlay.cuts, screens = Self.visible(for: window.frame)
        func isSeen(past covers: [CGRect]) -> Bool { parts.contains { Self.isSeen($0, past: covers, on: screens) } }
        guard !isSeen(past: covers.map(\.target.frame) + cuts) else { return nil }
        let front = covers.first { cover in parts.contains { $0.intersects(cover.target.frame) } }?.target
        // Its app's own sheets and lists are under the overlay, which has them cut out.
        let app = front.flatMap { $0.pid == window.pid ? nil : $0.app }
        return Cover(words: "behind \(app ?? "another window")", stays: !isSeen(past: covers.filter { $0.level > 0 }.map(\.target.frame) + cuts))
    }

    /// Why a mark out of sight cannot be seen, in words, when its window is on the screen. `list` is the window list.
    func whyHidden(_ id: Mark.ID, in list: [[String: Any]]) -> String? {
        switch edgePast(id) {
        case .window: "past the window's edge"
        case .screen: "past the screen's edge"
        case nil: cover(of: id, in: list)?.words
        }
    }

    /// `parts(of:_:)` of a mark in points from `window`'s top left, in global ones.
    static func parts(of mark: Mark, on window: Tracked) -> [CGRect]? {
        mark.livePin.map { parts(of: $0, Settings.shared.data.ui.markStyle.pin).map { $0.offsetBy(dx: window.frame.minX, dy: window.frame.minY) } }
    }

    /// Whether `pin`, which went, would show if it came back now on `window`, its own. With that closed, it comes back on the screen.
    /// One the person took away at the edge its place is past comes back too, out of sight.
    func wouldShow(_ pin: LiveInk.SentPin, on window: Target?) -> Bool {
        guard let target = window else { return true }
        let local = Self.translated(pin.mark, by: CGVector(dx: -pin.origin.x, dy: -pin.origin.y))
        return target.onScreen && windows[target.id]?.isAway != true && (pin.isAtEdge || Self.fits(local, in: target.frame.size))
    }

    /// The marks on windows that are back on the screen and about to show again, but for those another window covers.
    var landing: Set<Mark.ID> {
        Set(windows.values.filter { $0.onScreen && $0.minimisingSince == nil && $0.showFrom != nil }.flatMap(\.pins).map(\.mark.id)).subtracting(covered)
    }

    /// The entries of `list`, the window list, in front of `window`'s marks. A lifted overlay's marks
    /// count as they will be once it is back above its window.
    private func windowsOver(_ window: Tracked, in list: [[String: Any]]) -> [[String: Any]] {
        let above = WindowList.above(window.id, in: list)
        return window.lift == nil ? WindowList.above(CGWindowID(window.overlay.windowNumber), in: above) : above
    }

    /// The windows of `list` that hide what of `window` is behind them, with their levels.
    private func hiding(_ window: Tracked, in list: [[String: Any]]) -> [(target: Target, level: Int)] {
        Self.hiding(in: windowsOver(window, in: list), own: ProcessInfo.processInfo.processIdentifier,
                    ownTitled: Set(Self.titledWindows().map { CGWindowID($0.windowNumber) }), screens: StateReport.screenFrames)
    }

    /// Those of `windows` that hide what is behind them. A panel over the ordinary windows that fills a screen is
    /// taken for a clear one, as a screen tool's is.
    nonisolated static func hiding(in windows: [[String: Any]], own: pid_t, ownTitled: Set<CGWindowID> = [],
                                   screens: [CGRect]) -> [(target: Target, level: Int)] {
        windows.compactMap { info in
            guard let (target, level) = covering(info, own: own, ownTitled: ownTitled) else { return nil }
            let isClearPanel = level > 0 && screens.contains(where: target.frame.contains)
            return isClearPanel ? nil : (target, level)
        }
    }

    /// The pin's teardrop, and the four sides of its box when it has one.
    nonisolated static func parts(of pin: LivePin, _ style: PinStyle) -> [CGRect] {
        guard let box = pin.area else { return [pin.square(style)] }
        let side = leastSeen * 2
        return [pin.square(style),
                CGRect(x: box.minX, y: box.minY, width: box.width, height: side), CGRect(x: box.minX, y: box.maxY - side, width: box.width, height: side),
                CGRect(x: box.minX, y: box.minY, width: side, height: box.height), CGRect(x: box.maxX - side, y: box.minY, width: side, height: box.height)]
    }

    /// Whether some of `square` can be made out on `screens`, with `covers` in front of it.
    nonisolated static func isSeen(_ square: CGRect, past covers: [CGRect], on screens: [CGRect]) -> Bool {
        var pieces = screens.map(square.intersection).filter { !$0.isEmpty }
        for cover in covers { pieces = pieces.flatMap { Self.pieces(of: $0, outside: cover) } }
        return pieces.contains { $0.width >= leastSeen && $0.height >= leastSeen }
    }

    private nonisolated static func pieces(of rect: CGRect, outside cover: CGRect) -> [CGRect] {
        let cut = rect.intersection(cover)
        guard !cut.isEmpty else { return [rect] }
        return [
            CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: cut.minY - rect.minY),
            CGRect(x: rect.minX, y: cut.maxY, width: rect.width, height: rect.maxY - cut.maxY),
            CGRect(x: rect.minX, y: cut.minY, width: cut.minX - rect.minX, height: cut.height),
            CGRect(x: cut.maxX, y: cut.minY, width: rect.maxX - cut.maxX, height: cut.height),
        ].filter { $0.width > 0 && $0.height > 0 }
    }
}
