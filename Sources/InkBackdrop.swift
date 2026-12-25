import AppKit

/// How light the screen is behind live ink, so each stroke and pin takes the colour that stands out
/// there (`InkContrast`). Each display is captured without Vignette's own windows when inking starts,
/// after an answer is drawn, and, while marks are on the screen, shortly after the person clicks,
/// scrolls, types or brings another app forward, since any of those can change what is behind
/// them. Each capture lights macOS's screen recording indicator for a moment, so nothing captures on a
/// timer. A capture is kept as a grid of 8 pt cells (`LivePacket.Luminance`). A mark eases to the colour a
/// new map gives it. Without Screen Recording there is no map, and the colour is the ice.
@MainActor
final class InkBackdrop {
    static let shared = InkBackdrop()

    struct Map {
        /// The display it covers, in global top-left points.
        let frame: CGRect
        let luminance: LivePacket.Luminance
    }

    private var maps: [Map] = []
    private var capturing: Task<Void, Never>?
    /// Counts the captures taken in, so a stroke knows its colour was chosen from an older one.
    private(set) var generation = 0

    /// The size of a map's cell, in points.
    static let cell: CGFloat = 8

    /// How long after the person's last click, scroll or key the maps are read again, in seconds, so
    /// a scroll or a burst of typing is read once it stops and what it changed has drawn.
    static let settle: TimeInterval = 0.3
    /// Whether the pointer is near the ink, from `LiveInk`. Only a click, scroll or key there, or an
    /// app coming forward, reads the screen again: one far from the ink changes nothing behind it.
    var isNearInk: () -> Bool = { true }

    private var interactions: Any?
    private var appCameForward: NSObjectProtocol?
    private var settling: DispatchWorkItem?

    /// Reads the maps again after the person's interactions while ink is on the screen, and stops once
    /// none is. Keys reach the monitor only while Vignette is trusted for Accessibility.
    func keepFresh() {
        guard interactions == nil else { return }
        let events: NSEvent.EventTypeMask = [.leftMouseUp, .rightMouseUp, .otherMouseUp, .scrollWheel, .keyDown]
        interactions = NSEvent.addGlobalMonitorForEvents(matching: events) { [weak self] _ in
            MainActor.assumeIsolated { self?.interacted(nearInk: self?.isNearInk() == true) }
        }
        appCameForward = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification,
                                                                          object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.interacted(nearInk: true) }
        }
    }

    private func interacted(nearInk: Bool) {
        guard InkClock.shared.showsInk else {
            interactions.map(NSEvent.removeMonitor)
            appCameForward.map(NSWorkspace.shared.notificationCenter.removeObserver)
            interactions = nil
            appCameForward = nil
            settling?.cancel()
            return
        }
        guard nearInk else { return }
        settling?.cancel()
        let read = DispatchWorkItem { [weak self] in self?.refresh() }
        settling = read
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.settle, execute: read)
    }

    /// Captures the displays again, and calls `read` once the new maps are in. A capture still on its
    /// way is dropped, and its `read` with it.
    func refresh(then read: (() -> Void)? = nil) {
        capturing?.cancel()
        let started = CACurrentMediaTime()
        capturing = Task { [weak self] in
            let captured = await Self.capture()
            guard !Task.isCancelled, let self, !captured.isEmpty else { return }
            self.maps = captured.map { Map(frame: $0.frame, luminance: $0.luminance) }
            self.generation += 1
            InkClock.shared.backdropChanged()
            Log.write("[live-ink] backdrop read displays=\(captured.count) ms=\(Int((CACurrentMediaTime() - started) * 1000))")
            read?()
        }
    }

    /// The brightness of the cell under `point`, in global top-left points, sRGB encoded from 0 to 1,
    /// or nil with no map there.
    func cell(at point: CGPoint) -> CGFloat? {
        maps.lazy.compactMap { $0.luminance.value(at: point) }.first
    }

    /// The brightness of the display holding `point`, in global top-left points, for coordinates that call
    /// that point `local`, or nil with no map there.
    func brightness(around point: CGPoint, reading local: CGPoint) -> LivePacket.Luminance? {
        maps.first { $0.frame.contains(point) }?.luminance.moved(by: CGVector(dx: local.x - point.x, dy: local.y - point.y))
    }

    /// The mean brightness, 0 to 1, under `rect` in global top-left points, or nil with no map there.
    func brightness(in rect: CGRect) -> CGFloat? {
        maps.lazy.compactMap { $0.luminance.mean(in: rect) }.first
    }
}
