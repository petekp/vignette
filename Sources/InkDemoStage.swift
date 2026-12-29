import AppKit

/// The small Mac's screen the demo plays on: its pins are drawn at the demo's half size.
final class InkDemoStage: SetupInkStage, GelStage {
    /// Scrolled out of the scroll view it is in, by more than `lead`.
    private(set) var isScrolledAway = false
    /// Runs as `isScrolledAway` changes.
    var scrolledAwayChanged: (() -> Void)?
    /// How near the edge the view counts as in sight, so the demo is already playing when its first row shows.
    private static let lead: CGFloat = 32
    private var scrolling: NSObjectProtocol?

    isolated deinit {
        if let scrolling { NotificationCenter.default.removeObserver(scrolling) }
    }

    override func viewDidMoveToWindow() {
        followScrolling()
        super.viewDidMoveToWindow()
    }

    private func followScrolling() {
        if let scrolling { NotificationCenter.default.removeObserver(scrolling) }
        scrolling = nil
        isScrolledAway = false
        guard window != nil, let clip = enclosingScrollView?.contentView else { return }
        clip.postsBoundsChangedNotifications = true
        scrolling = NotificationCenter.default.addObserver(forName: NSView.boundsDidChangeNotification, object: clip, queue: nil) { [weak self, weak clip] _ in
            MainActor.assumeIsolated {
                guard let self, let clip else { return }
                self.scrolled(in: clip)
            }
        }
    }

    private func scrolled(in clip: NSClipView) {
        let away = !convert(bounds, to: clip).insetBy(dx: 0, dy: -Self.lead).intersects(clip.bounds)
        guard away != isScrolledAway else { return }
        isScrolledAway = away
        scrolledAwayChanged?()
    }

    var pinScale: CGFloat { InkDemoPlayer.pinScale }
}
