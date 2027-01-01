import AppKit

extension LiveWindows {
    /// A window's overlay floated over normal windows, and why.
    struct Lift: Equatable {
        enum Cause: Equatable {
            /// Its app came forward, and raises its windows over every other app's.
            case activating
            /// Its app is getting the keys back from Vignette (`FocusReturn`), and brings its window to the front over
            /// the overlay. Of an app that is already frontmost macOS says nothing, and Dia does it about 20 ms later.
            /// Of another macOS says that it comes forward too late: an overlay floated then is up after the window is.
            case keysBack
            /// No window covers its marks or the popovers hung from them. macOS brings a window forward at every press
            /// on it, over an overlay at its own level, which would be missing until the next tick.
            case clear
            /// Its marks show over live ink's veil. `coveredBy`: the windows over its marks as it rose.
            case overVeil(coveredBy: Set<CGWindowID>)
        }

        let cause: Cause
        let since: CFTimeInterval

        /// How long an app is given to bring its windows forward.
        static let limit: CFTimeInterval = 0.5
        /// Over every app's normal windows, and under the dim and Vignette's floating windows, as the
        /// screen's overlay rests. The popovers hung from the overlay take its level.
        static let level = LiveInkOverlay.restingLevel

        /// Whether the overlay goes back down, just above its window: once no other app's window
        /// overlaps it from above, after its app came forward; as soon as one does, while its app
        /// takes the keys back; and after `limit` either way. Over the veil it stays until the veil is gone
        /// (`sinkFromVeil`), or a window that was not over its marks as it rose is (`marksCoveredBy`). Clear, it
        /// stays until a window covers any of it.
        func ends(coveredByAnotherApp covered: Bool, marksCoveredBy windows: Set<CGWindowID>, at now: CFTimeInterval) -> Bool {
            switch cause {
            case .activating: !covered || now - since > Self.limit
            case .keysBack: covered || now - since > Self.limit
            case .clear: !windows.isEmpty
            case .overVeil(let before): !windows.isSubset(of: before)
            }
        }
    }

    // MARK: Clear of other windows

    /// Floats the overlay while nothing covers its window. A window dragged over it would pass under its marks for a
    /// frame, so not while the button is down.
    func floatIfClear(_ window: Tracked, now: CFTimeInterval) {
        guard window.host == nil, window.lift == nil, !buttonDown, now >= floatsFrom else { return }
        let infos = WindowList.above(window.id, in: windowList()), above = infos.compactMap(WindowList.id)
        guard Self.windows(infos, covering: window.reach).isEmpty else { return }
        // Its marks stay behind a popover that hangs over them from a window in front.
        let inFront = Set(windows.values.filter { $0.lift != nil && above.contains($0.id) }.map { CGWindowID($0.overlay.windowNumber) })
        lift([window], .clear, behind: above.last(where: inFront.contains))
    }

    /// Other windows are about to come forward: the clear overlays they may cover go back above their windows first.
    func sinkClear(where test: (Tracked) -> Bool) {
        let sinking = windows.values.filter { $0.lift?.cause == .clear && test($0) }
        guard !sinking.isEmpty else { return }
        floatsFrom = CACurrentMediaTime() + Lift.limit
        sinking.forEach(lower)
    }

    /// A key in an app may open a window of its own, such as a suggestion list or a sheet, which comes up over its
    /// window and has to be over the marks too.
    func keyPressed(in pid: pid_t?) {
        guard windows.values.contains(where: { $0.pid == pid && $0.host == nil }) else { return }
        sinkClear { $0.pid == pid }
        floatsFrom = CACurrentMediaTime() + Lift.limit
        for window in windows.values where window.pid == pid {
            window.overlay.marks.keepPopoversHidden(from: CACurrentMediaTime())
            // The key may close the list or the sheet that its marks are cut out under.
            if !window.overlay.cuts.isEmpty { activeUntil = max(activeUntil, CACurrentMediaTime() + 0.6) }
        }
    }

    /// A press brings the window under the pointer forward.
    func pressed(at point: NSPoint) {
        guard windows.values.contains(where: { $0.lift?.cause == .clear }) else { return }
        let pressed = CGWindowID(NSWindow.windowNumber(at: point, belowWindowWithWindowNumber: 0))
        let entry = WindowList.describe([pressed])
        sinkClear { $0.id != pressed && !Self.windows(entry, covering: $0.reach).isEmpty }
    }

    // MARK: Over the veil

    /// Raises the overlays that hold `pin` or one of `others` in front of the veil's panel, so their marks and the
    /// comment field are not dimmed. One with a mark that another window covers stays down, since that mark would show
    /// through the window. `pin` itself does not count: the person has just drawn it over whatever is there. `list` is
    /// the window list.
    func riseOverVeil(_ pin: Mark.ID, and others: Set<Mark.ID>, among list: [[String: Any]] = WindowList.onScreen()) {
        let began = CACurrentMediaTime()
        for window in windows.values where window.onScreen {
            // On one of Vignette's floating windows the overlay is over the veil as it is.
            if let host = window.host, host.level > Lift.level { continue }
            let holdsPin = window.pins.contains { $0.mark.id == pin }
            let wasOver = window.isOverVeil
            guard holdsPin || wasOver || window.pins.contains(where: { others.contains($0.mark.id) }) else { continue }
            if holdsPin || !wasOver {
                let above = WindowList.above(window.id, in: list)
                guard wasOver || Self.windows(above, covering: window.extents { $0 != pin }).isEmpty else {
                    Log.write("[live-ink] window=\(window.id) stays under the veil: a window covers one of its marks")
                    continue
                }
                window.lift = Lift(cause: .overVeil(coveredBy: Self.windows(above, covering: window.extents())), since: began)
            }
            // A child stays with its window, whatever its level.
            window.overlay.parent?.removeChildWindow(window.overlay)
            window.overlay.level = Lift.level
            // One at the level already may be under the panel: its app came forward, or the panel is new.
            window.overlay.orderFrontRegardless()
            orderChanged()
            guard !wasOver else { continue }
            Log.write("[live-ink] window=\(window.id) over the veil in=\(Int((CACurrentMediaTime() - began) * 1_000_000))us")
        }
    }

    /// The veil is gone: the overlays that were over it go back just above their windows.
    func sinkFromVeil() {
        windows.values.filter(\.isOverVeil).forEach(sink)
    }

    /// Ends the lift. Ordering an overlay whose window is away would bring it onto the Space the person is on, so that
    /// one only gets its level back.
    func lower(_ window: Tracked) {
        // Read now, since `onScreen` is as old as the last tick, and before the level drops: until it is ordered, the
        // overlay may be behind its window.
        let isOnScreen = WindowList.describe([window.id]).first?[kCGWindowIsOnscreen as String] as? Bool == true
        window.lift = nil
        window.overlay.level = window.host?.level ?? .normal
        orderChanged()
        if isOnScreen { orderAbove(window) }
    }

    func sink(_ window: Tracked) {
        lower(window)
        Log.write("[live-ink] window=\(window.id) back from over the veil")
    }

    /// The backmost overlay over the veil, which the veil's panel has to stay under.
    var backmostOverVeil: CGWindowID? {
        let raised = windows.values.filter(\.isOverVeil).map { CGWindowID($0.overlay.windowNumber) }
        guard raised.count > 1 else { return raised.first }
        return windowList().compactMap(WindowList.id).last(where: raised.contains)
    }

    /// The ordinary windows in `windows`, the window list's entries, that cover part of one of `extents`. Of Vignette's
    /// own only the titled ones do: its overlays and popovers are clear, or belong to the marks.
    static func windows(_ windows: [[String: Any]], covering extents: [CGRect]) -> Set<CGWindowID> {
        self.windows(windows, covering: extents, own: ProcessInfo.processInfo.processIdentifier,
                     ownTitled: Set(titledWindows().map { CGWindowID($0.windowNumber) }))
    }

    nonisolated static func windows(_ windows: [[String: Any]], covering extents: [CGRect], own: pid_t, ownTitled: Set<CGWindowID>) -> Set<CGWindowID> {
        Set(windows.compactMap { info in
            guard info[kCGWindowLayer as String] as? Int == 0, let id = info[kCGWindowNumber as String] as? CGWindowID,
                  info[kCGWindowOwnerPID as String] as? pid_t != own || ownTitled.contains(id),
                  (info[kCGWindowAlpha as String] as? Double ?? 1) > 0,
                  let frame = WindowList.bounds(info), WindowList.canCover(frame),
                  extents.contains(where: frame.intersects) else { return nil }
            return id
        })
    }
}

extension LiveWindows.Tracked {
    var isOverVeil: Bool {
        if case .overVeil = lift?.cause { true } else { false }
    }

    /// The overlay and the popovers hung from it, in global top-left points. A popover's panel is clear past its arrow and shadow.
    var reach: [CGRect] {
        ([overlay] + (overlay.childWindows ?? [])).map { window in
            let popover = (window as? PopoverPanel)?.bodyOnScreen?.insetBy(dx: -PopoverShadow.room, dy: -PopoverShadow.room)
            return StateReport.flipped(popover ?? window.frame)
        }
    }

    /// Where its marks that show are drawn, in global top-left points.
    func extents(where test: (Mark.ID) -> Bool = { _ in true }) -> [CGRect] {
        pins.filter { !$0.aside && !$0.outside && test($0.mark.id) }
            .compactMap { ($0.extent ?? $0.mark.shapeExtent)?.offsetBy(dx: frame.minX, dy: frame.minY) }
    }
}
