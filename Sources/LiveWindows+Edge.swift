import AppKit

// MARK: Marks past an edge

extension LiveWindows {
    enum Edge { case window, screen }

    /// The edge a mark's own place is past, on a window on the screen, whatever is in front of it.
    func edgePast(_ id: Mark.ID) -> Edge? {
        guard let (mark, window) = placed(id), window.onScreen else { return nil }
        guard Self.fits(mark, in: window.frame.size) else { return .window }
        guard let parts = Self.parts(of: mark, on: window) else { return nil }
        return parts.contains { Self.isSeen($0, past: [], on: Self.visible(for: window.frame)) } ? nil : .screen
    }

    /// The nearest place to its own where a pin past an edge can be seen, in points from its window's top left. Nil when it is
    /// past none, or when nothing of its window is on a screen.
    func placeAtEdge(of id: Mark.ID) -> Pin.Place? {
        guard edgePast(id) != nil, let (mark, window) = placed(id), let pin = mark.livePin else { return nil }
        let whole = CGRect(origin: .zero, size: window.frame.size)
        let screens = Self.visible(for: window.frame).map { $0.offsetBy(dx: -window.frame.minX, dy: -window.frame.minY) }
        let shared = { (screen: CGRect) in
            let part = screen.intersection(whole)
            return part.isNull ? 0 : part.width * part.height
        }
        guard let screen = screens.max(by: { shared($0) < shared($1) }), shared(screen) > 0 else { return nil }
        let inside = LiveBoxDrag.fitted(pin.place, in: screen.intersection(whole))
        let marker = pin.put(at: inside).square(Settings.shared.data.ui.markStyle.pin)
        return LiveBoxDrag.fitted(inside.offsetBy(LiveInk.offset(moving: marker, into: screen)), in: screen.intersection(whole))
    }

    /// The part of each screen where a window with `frame` can be seen.
    static func visible(for frame: CGRect) -> [CGRect] {
        NSScreen.screens.map {
            visible(for: frame, on: StateReport.flipped($0.frame), free: StateReport.flipped($0.visibleFrame), cameraHousing: $0.safeAreaInsets.top)
        }
    }

    /// `free` is what the menu bar and the Dock leave of `screen`. They are over every window but one in full screen, which
    /// reaches from the top of the screen, or from under its camera housing, to the bottom. The menu bar ends below the housing.
    nonisolated static func visible(for frame: CGRect, on screen: CGRect, free: CGRect, cameraHousing: CGFloat = 0) -> CGRect {
        let isAtTop = frame.minY < screen.minY + cameraHousing + 0.5, isAtBottom = abs(frame.maxY - screen.maxY) <= 1
        let isInFullScreen = frame.intersects(screen) && isAtTop && isAtBottom
        return isInFullScreen ? screen : free
    }
}
