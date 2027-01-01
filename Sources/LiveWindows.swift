import AppKit
import QuartzCore

/// The windows that have live ink marks, and the marks on them (docs/live-ink.md). A mark belongs to
/// the window it was drawn on and keeps its offset from the window's top-left, whatever the window's
/// content does and whatever size the window takes. Each such window has an overlay window of its
/// own, ordered just above it, so windows in front cover its marks. While none does, it floats (`Lift`). The marks move with their window
/// on every display frame, fade out as it minimises and back once it is on the screen again, and go
/// when it closes.
@MainActor
final class LiveWindows {
    /// Marks whose window closed, given where they stood on the screen.
    var onGone: (([Mark]) -> Void)?
    /// Marks whose window moved, changed size, or is leaving the screen.
    var onMoved: ((Set<Mark.ID>) -> Void)?
    /// Overlays were raised to the level `LiveInkOverlay` rests at, in front of what is there.
    var onLifted: (() -> Void)?
    /// The unsent pins, which `covered` is kept for.
    var drafts: (() -> Set<Mark.ID>)?
    /// When a popover last went along with a moving box.
    var noteMovedAt: CFTimeInterval = 0
    /// The unsent pins on windows on the screen that the person cannot see, at the last look (`lookForCovered`).
    var covered: Set<Mark.ID> = []
    var lastCoverLook: CFTimeInterval = 0
    /// The rect a mark draws in, its stroke, edge and shadows included, in the mark's own coordinates.
    var drawnExtent: ((Mark) -> CGRect?)?

    var windows: [CGWindowID: Tracked] = [:]
    /// The overlay of the next window to get a mark, made while the chord is held (`readySpare`).
    var spare: WindowOverlay?
    /// The window list as this tick read it (`windowList`).
    var tickList: [[String: Any]]?
    var isTicking = false
    /// The window list as a pin is placed, read once (`LiveInk.placePin`). Nil at any other time.
    var listAtRelease: [[String: Any]]?
    /// A mark was placed from a list read since the last tick, so the next one looks at nothing: what it would read waits until
    /// the window server has ordered the mark's overlay.
    var hasJustPlaced = false
    var link: ScreenLink?
    var monitors: [Any] = []
    var observers: [(NotificationCenter, Any)] = []
    /// One per app with marked windows: says when one of them starts to move or resize, which
    /// the window list alone would see only at the next tick, a tenth of a second later at rest.
    var watchers: [pid_t: AXObserver] = [:]
    /// Until when the tick runs at the display's rate: something may be moving a window.
    var activeUntil: CFTimeInterval = 0 { didSet { if activeUntil > oldValue { link?.rate = .default } } }
    var lastIdleTick: CFTimeInterval = 0
    var buttonDown = false
    /// Until when no overlay floats for being clear: another window is coming forward.
    var floatsFrom: CFTimeInterval = 0
    /// The apps whose page tree has been asked for, or that need none: an app keeps its tree until it
    /// quits.
    var askedForTree = Set<pid_t>()

    /// How long a window back on the screen, from the Dock, another Space or a hidden app, is let land
    /// before its marks show. Not motion: the motion setting leaves it as it is.
    static let landing: CFTimeInterval = 0.2

    var isEmpty: Bool { windows.isEmpty }

    /// One window with marks.
    @MainActor
    final class Tracked {
        let id: CGWindowID
        let pid: pid_t
        let app: String?
        /// From the window list, in global top-left points.
        var frame: CGRect
        let overlay: WindowOverlay
        /// Vignette's own window the overlay hangs from as a child window, so AppKit keeps the overlay
        /// just above it, at its level, whenever it is ordered. Nil for another app's window.
        weak var host: NSWindow?
        var pins: [Placed] = []
        var onScreen = true
        /// When its hidden marks show again: the window is back on the screen and has landed.
        var showFrom: CFTimeInterval?
        /// Floated over normal windows while its app may raise its windows over the overlay.
        var lift: Lift?
        /// Faded because the person asked to minimise it.
        var minimisingSince: CFTimeInterval?
        /// Its marks are faded: it is minimising, or back on the screen and still landing.
        var isAway: Bool { minimisingSince != nil || showFrom != nil }
        /// Accessibility calls for this window wait on its app, one at a time.
        let queue: DispatchQueue
        var reorders = 0
        /// It moved since it last came to rest.
        var moved = false
        /// Accessibility says when it moves.
        var tellsOfMoves = false
        var element: AXUIElement?

        init(id: CGWindowID, pid: pid_t, app: String?, frame: CGRect, host: NSWindow?, overlay: WindowOverlay = WindowOverlay()) {
            self.id = id
            self.pid = pid
            self.app = app
            self.frame = frame
            self.host = host
            self.overlay = overlay
            queue = DispatchQueue(label: "live-ink.window.\(id)", qos: .userInitiated)
        }
    }

    /// One mark on a window.
    struct Placed {
        /// In points from the window's top-left.
        var mark: Mark
        /// The rect it draws in (`drawnExtent`), in the same coordinates, which the overlay covers.
        var extent: CGRect?
        /// Its point is past the window's edge, after the window shrank: hidden until the window grows
        /// over it again.
        var outside = false
        /// Its opacity while it shows: faint while the answer points elsewhere (`light`), so it comes
        /// back faint after it was hidden.
        var strength: Float = 1
        /// Kept on its window, drawn at no opacity and not counted as shown (`setAside`).
        var aside = false
        var opacity: Float { aside ? 0 : strength }
    }

    /// Whether a pin is drawn: its window is not away and covers its point. Set aside, it is drawn at
    /// no opacity.
    private static func isDrawn(_ pin: Placed, on window: Tracked) -> Bool { !window.isAway && !pin.outside }

    private static func shows(_ pin: Placed, on window: Tracked) -> Bool { isDrawn(pin, on: window) && !pin.aside }

    // MARK: Marks

    /// Puts `mark`, in global top-left points, on `target`, at its offset from the window's top-left.
    func pin(_ mark: Mark, to target: Target) { pin([(mark, target)]) }

    /// Puts each mark on its target, as `pin(_:to:)` does, fitting each window's overlay once.
    func pin(_ marks: [(mark: Mark, target: Target)]) {
        var pinned: [CGWindowID: Tracked] = [:]
        for (mark, target) in marks {
            let window = tracked(target)
            let origin = window.frame.origin
            window.pins.removeAll { $0.mark.id == mark.id }
            let local = Self.translated(mark, by: CGVector(dx: -origin.x, dy: -origin.y))
            window.pins.append(Placed(mark: local, extent: drawnExtent?(local), outside: !Self.fits(local, in: window.frame.size)))
            askForTree(of: window, at: Self.point(of: mark))
            pinned[window.id] = window
        }
        guard !pinned.isEmpty else { return }
        for window in pinned.values {
            fitOverlay(window)
            fadeOutUndrawn(window)
        }
        start()
    }

    /// Asks the window's app for its page tree, once while it runs.
    private func askForTree(of window: Tracked, at point: CGPoint) {
        let pid = window.pid
        guard askedForTree.insert(pid).inserted else { return }
        window.queue.async { [weak self] in
            guard !WindowAccessibility.requestTree(pid: pid, at: point) else { return }
            let owner = self
            DispatchQueue.main.async { MainActor.assumeIsolated { _ = owner?.askedForTree.remove(pid) } }
        }
    }

    /// Takes the styles' sizes again, after a tweak changed them.
    func restyle() {
        for window in windows.values {
            for index in window.pins.indices { window.pins[index].extent = drawnExtent?(window.pins[index].mark) }
            fitOverlay(window)
        }
    }

    func popover(of id: Mark.ID) -> ReplyPopover? {
        windows.values.lazy.compactMap { $0.overlay.marks.popover(of: id) }.first
    }

    /// Hangs the person's note from `place`'s anchor, in global top-left points, on the window that
    /// mark is on, and lets go of it on every other. Without `takingKeys`, a note hung the first time
    /// opens without the keys.
    func hang(_ note: LiveNotePopover?, place: PopoverPlace?, takingKeys: Bool = true) {
        for window in windows.values {
            window.overlay.marks.hang(note, place: place?.offsetBy(dx: -window.frame.minX, dy: -window.frame.minY), takingKeys: takingKeys)
        }
    }

    func remove(_ ids: Set<Mark.ID>) {
        guard !ids.isEmpty else { return }
        for window in windows.values { window.pins.removeAll { ids.contains($0.mark.id) } }
        dropEmpty()
    }

    func removeAll() {
        for window in windows.values { retire(window.overlay) }
        windows = [:]
        stop()
    }

    /// Fades the overlay's marks out, then closes it, once a popover on it has faded too.
    private func retire(_ overlay: WindowOverlay) {
        overlay.marks.removeAll()
        let fade = max(LiveMarksLayer.removalFade, overlay.popoverLeave)
        guard fade > 0 else { overlay.close(); return }
        DispatchQueue.main.asyncAfter(deadline: .now() + fade) { overlay.close() }
    }

    /// Every mark where it is drawn now, in global top-left points, with whether it shows.
    var marks: [(mark: Mark, shown: Bool, window: CGWindowID)] {
        windows.values.flatMap { window in
            window.pins.map { pin in
                let offset = CGVector(dx: window.frame.minX, dy: window.frame.minY)
                return (Self.translated(pin.mark, by: offset), Self.shows(pin, on: window) && window.onScreen, window.id)
            }
        }
    }

    func window(of id: Mark.ID) -> CGWindowID? {
        windows.values.first { $0.pins.contains { $0.mark.id == id } }?.id
    }

    /// Whether a mark that shows, on a window on the screen and not set aside, passes `test`.
    func containsShown(where test: (Mark.ID) -> Bool) -> Bool {
        windows.values.contains { window in window.onScreen && window.pins.contains { Self.shows($0, on: window) && test($0.mark.id) } }
    }

    /// Hides these marks where they are, on their windows.
    func setAside(_ ids: Set<Mark.ID>) { changeAside(ids, to: true) }

    func bringBack(_ ids: Set<Mark.ID>) { changeAside(ids, to: false) }

    func changeMark(_ id: Mark.ID, _ change: (inout Mark) -> Void) {
        for window in windows.values {
            for index in window.pins.indices where window.pins[index].mark.id == id { change(&window.pins[index].mark) }
        }
    }

    private func changeAside(_ ids: Set<Mark.ID>, to aside: Bool) {
        let duration = aside ? Settings.shared.motionUI.liveInkHideFade : Settings.shared.motionUI.liveInkShowFade
        for window in windows.values {
            for index in window.pins.indices where ids.contains(window.pins[index].mark.id) { window.pins[index].aside = aside }
            fadeToOpacity(window, duration: duration) { ids.contains($0.mark.id) }
        }
    }

    var marksLayers: [LiveMarksLayer] { windows.values.map(\.overlay.marks) }

    func show(markStyle: MarkStyle, textStyle: TextStyle, drawingOn: Set<Mark.ID>, heldBack: Set<Mark.ID> = [],
              pulsing: Set<Mark.ID>, failed: Set<Mark.ID> = [], finishing: [Mark.ID: LiveMarksLayer.Finish] = [:], overDark: Set<Mark.ID> = []) {
        for window in windows.values {
            window.overlay.marks.show(window.pins.map(\.mark), markStyle: markStyle, textStyle: textStyle,
                                      drawingOn: drawingOn, heldBack: heldBack, pulsing: pulsing, failed: failed, finishing: finishing, overDark: overDark)
            fadeOutUndrawn(window)
        }
    }

    var stateJSON: [[String: Any]] {
        windows.values.sorted { $0.id < $1.id }.map { window in
            [
                "id": Int(window.id),
                "app": window.app ?? NSNull(),
                "frame": [window.frame.minX, window.frame.minY, window.frame.width, window.frame.height].map { Int($0.rounded()) },
                "onScreen": window.onScreen,
                "overlay": StateReport.topLeft(window.overlay.frame, primaryHeight: StateReport.primaryHeight),
                "reorders": window.reorders,
                "marks": window.pins.count,
            ]
        }
    }

    /// Draws the marks of `all` that are not `lit` faint, as an answer's action points at its own
    /// findings. A hidden mark takes its strength when it shows again.
    func light(_ lit: Set<Mark.ID>, among all: Set<Mark.ID>) {
        for window in windows.values {
            for index in window.pins.indices where all.contains(window.pins[index].mark.id) {
                window.pins[index].strength = lit.contains(window.pins[index].mark.id) ? 1 : Self.unlitOpacity
            }
            fadeToOpacity(window, duration: 0.18 * Settings.shared.motionScale) { all.contains($0.mark.id) }
        }
    }

    private static let unlitOpacity: Float = 0.2

    /// The point that says which window a mark goes on: a loop's or a box's centre, an arrow's head,
    /// a note's tag, a point pin's tip.
    nonisolated static func point(of mark: Mark) -> CGPoint {
        if let pin = mark.livePin, pin.area == nil { return pin.tip }
        return switch mark.geometry {
        case .rectangle(let frame), .ellipse(let frame): CGPoint(x: frame.midX, y: frame.midY)
        case .arrow(let arrow): arrow.end
        case .text(let text): text.origin
        }
    }

    /// Whether `mark`, in points from its window's top-left, has its point inside a window of `size`.
    /// A popover, the person's note or a reply, may hang past the window's edge, so it always fits.
    nonisolated static func fits(_ mark: Mark, in size: CGSize) -> Bool {
        mark.popover != nil || CGRect(origin: .zero, size: size).contains(point(of: mark))
    }

    // MARK: Hiding with the window

    /// Fades the drawn pins of `window` that pass `test` to their opacity. A pin that is not drawn takes
    /// its opacity when it shows again.
    private func fadeToOpacity(_ window: Tracked, duration: CFTimeInterval, where test: (Placed) -> Bool = { _ in true }) {
        for pin in window.pins where Self.isDrawn(pin, on: window) && test(pin) {
            window.overlay.marks.fade(pin.mark.id, to: pin.opacity, duration: duration)
        }
    }

    func fadeOut(_ window: Tracked, duration: CFTimeInterval) {
        for pin in window.pins { window.overlay.marks.fade(pin.mark.id, shown: false, duration: duration) }
    }

    func showAgain(_ window: Tracked, now: CFTimeInterval) {
        guard window.onScreen, window.minimisingSince == nil, let from = window.showFrom, now >= from else { return }
        window.showFrom = nil
        fadeToOpacity(window, duration: Settings.shared.motionUI.liveInkShowFade)
        Log.write("[live-ink] window=\(window.id) marks back")
    }

    /// After a resize, hides the marks whose point the window no longer covers and shows those it
    /// covers again.
    func fitMarks(_ window: Tracked) {
        var hid = Set<Mark.ID>(), back = Set<Mark.ID>()
        for index in window.pins.indices {
            let outside = !Self.fits(window.pins[index].mark, in: window.frame.size)
            guard outside != window.pins[index].outside else { continue }
            window.pins[index].outside = outside
            if outside { hid.insert(window.pins[index].mark.id) } else { back.insert(window.pins[index].mark.id) }
        }
        guard !hid.isEmpty || !back.isEmpty else { return }
        if !window.isAway {
            for id in hid { window.overlay.marks.fade(id, shown: false, duration: Settings.shared.motionUI.liveInkHideFade) }
        }
        fadeToOpacity(window, duration: Settings.shared.motionUI.liveInkShowFade) { back.contains($0.mark.id) }
        Log.write("[live-ink] window=\(window.id) resized: marks outside=\(hid.count) back=\(back.count)")
    }

    // MARK: Windows

    private func tracked(_ target: Target) -> Tracked {
        if let window = windows[target.id] {
            follow(window, to: target.frame)
            return window
        }
        let host = target.pid == ProcessInfo.processInfo.processIdentifier
            ? Self.titledWindows().first { CGWindowID($0.windowNumber) == target.id } : nil
        let window = Tracked(id: target.id, pid: target.pid, app: target.app, frame: target.frame, host: host, overlay: takeSpare())
        windows[target.id] = window
        // Vignette's own window moves its child with it.
        if host == nil { watch(window) }
        window.overlay.place(over: target.frame, extent: target.frame)
        window.onScreen = target.onScreen
        if window.onScreen { orderAbove(window) }
        return window
    }

    /// Puts the overlay just above its window, at the normal level, or back on its own window as its
    /// child.
    func orderAbove(_ window: Tracked) {
        orderChanged()
        if let host = window.host {
            if window.overlay.parent !== host { host.addChildWindow(window.overlay, ordered: .above) }
            return
        }
        window.overlay.level = .normal
        window.overlay.order(.above, relativeTo: Int(window.id))
    }

    /// The overlay covers the window and every mark that reaches past its edge.
    func fitOverlay(_ window: Tracked) {
        var extent = window.frame
        for pin in window.pins {
            guard let drawn = pin.extent else { continue }
            extent = extent.union(drawn.offsetBy(dx: window.frame.minX, dy: window.frame.minY))
        }
        // Nothing past the window's screen shows, so the overlay stops there.
        let centre = CGPoint(x: window.frame.midX, y: window.frame.midY)
        if let screen = StateReport.screenFrames.first(where: { $0.contains(centre) }) {
            extent = extent.intersection(screen.union(window.frame))
        }
        window.overlay.place(over: window.frame, extent: extent)
    }

    /// Fades out at once the marks drawn on the overlay that should not be: a mark first drawn while
    /// its window is away, or past its edge, starts hidden.
    private func fadeOutUndrawn(_ window: Tracked) {
        for pin in window.pins where !Self.isDrawn(pin, on: window) && window.overlay.marks.isShown(pin.mark.id) {
            window.overlay.marks.fade(pin.mark.id, shown: false, duration: 0)
        }
    }

    private func dropEmpty() {
        for (id, window) in windows where window.pins.isEmpty {
            retire(window.overlay)
            windows[id] = nil
        }
        for window in windows.values { fitOverlay(window) }
        if windows.isEmpty { stop() }
    }

    nonisolated static func translated(_ mark: Mark, by offset: CGVector) -> Mark {
        var moved = mark
        switch mark.geometry {
        case .rectangle(let frame): moved.geometry = .rectangle(frame.offsetBy(dx: offset.dx, dy: offset.dy))
        case .ellipse(let frame): moved.geometry = .ellipse(frame.offsetBy(dx: offset.dx, dy: offset.dy))
        case .arrow(var arrow):
            arrow.start = arrow.start.moved(by: offset)
            arrow.end = arrow.end.moved(by: offset)
            arrow.via = arrow.via.map { $0.moved(by: offset) }
            moved.geometry = .arrow(arrow)
        case .text(var text):
            text.origin = text.origin.moved(by: offset)
            moved.geometry = .text(text)
            moved.popover = mark.popover?.offsetBy(dx: offset.dx, dy: offset.dy)
        }
        moved.focus = mark.focus?.moved(by: offset)
        moved.livePin = mark.livePin?.moved(by: offset)
        return moved
    }
}
