import AppKit

/// The panel of a live comment's note or reply, a child of the window its mark is drawn on. VoiceOver hears a popover.
@MainActor
final class HangingPanel: PopoverPanel {
    /// Whether it may have the keys. macOS hands them to any window that takes them when another of Vignette's closes.
    var takesKeys = false

    override init() {
        super.init()
        setAccessibilityRole(.popover)
    }

    override var canBecomeKey: Bool { takesKeys }
    override var hasRoomOnEverySide: Bool { true }

    private var watchingHost: NSObjectProtocol?

    /// Shows it as a child of `window`, over it and on its Spaces. `resized` runs each time `window` changes size: a child
    /// moves with its parent's corner, and its mark may stay.
    func attach(to window: NSWindow, resized: @escaping @MainActor () -> Void) {
        if parent !== window {
            parent?.removeChildWindow(self)
            stopWatchingHost()
            watchingHost = NotificationCenter.default.addObserver(forName: NSWindow.didResizeNotification, object: window, queue: nil) { _ in
                MainActor.assumeIsolated(resized)
            }
        }
        let changesLevel = level != window.level
        if changesLevel { level = window.level }
        if collectionBehavior != window.collectionBehavior { collectionBehavior = window.collectionBehavior }
        let isInFront = isVisible && window.childWindows?.last === self
        guard !isInFront || changesLevel else { return }
        window.addChildWindow(self, ordered: .above)
        // The mark goes on a window that has been on the screen.
        passOverInWindowScreenshots()
        watchPointer()
    }

    func takeDown() {
        stopWatchingHost()
        stopWatchingPointer()
        parent?.removeChildWindow(self)
        orderOut(nil)
    }

    private func stopWatchingHost() {
        watchingHost.map(NotificationCenter.default.removeObserver)
        watchingHost = nil
    }

    /// A body of `size` hung from `at` on `edge`, with its arrow at the middle of that edge as far as the body reaches,
    /// `at` and `visible` in global top-left points.
    static func drawn(_ size: CGSize, content: CGSize, hungFrom at: CGRect, edge: PopoverPlace.Edge, on visible: CGRect?, shares: PopoverShares) -> Drawn {
        let ui = Settings.shared.data.ui, placed = PopoverPlace.body(size, hungFrom: at, edge: edge, on: visible)
        let body = CGRect(x: placed.minX.rounded(), y: placed.minY.rounded(), width: size.width, height: size.height)
        let side: PinPopoverPlace.Side = switch edge { case .left: .left; case .right: .right; case .below: .under; case .above: .over }
        let length = side.isBeside ? size.height : size.width, nearest = min(ui.pinPopoverArrow * PopoverOutline.footShare + 1, length / 2)
        let along = min(max((side.isBeside ? at.midY - body.minY : at.midX - body.minX).rounded(), nearest), length - nearest)
        let outline = PopoverOutline(side: side, body: size, along: along, arrow: ui.pinPopoverArrow, corner: ui.pinPopoverCorner)
        let tip = switch side {
        case .right: CGPoint(x: body.minX - outline.arrow, y: body.minY + along)
        case .left: CGPoint(x: body.maxX + outline.arrow, y: body.minY + along)
        case .under: CGPoint(x: body.minX + along, y: body.minY - outline.arrow)
        case .over: CGPoint(x: body.minX + along, y: body.maxY + outline.arrow)
        }
        return Drawn(outline: outline, shares: shares, thickness: ui.popoverThickness, content: CGRect(origin: .zero, size: content),
                     tip: StateReport.flipped(CGRect(origin: tip, size: .zero)).origin)
    }
}
