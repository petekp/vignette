import AppKit

extension Notification.Name {
    /// A reply's popover moved, changed size, or faded in or out: the × and the actions laid over it follow.
    static let liveReplyChanged = Notification.Name("LiveReplyChanged")
}

/// A reply shown as a popover from a view of the overlay it is drawn on. It holds only words: its
/// window lets every click through, as a note on the overlay does, and never has the keys. The answer's × and actions
/// are panels of their own, children of its window (`carry`). A button inside it would take the person's keys on
/// macOS 15.
@MainActor
final class ReplyPopover {
    private let hanging = HangingPopover()
    private let view = ReplyView(frame: .zero)
    private weak var host: NSView?
    private var shown: (text: String, quote: String?, notice: String?, agent: String?, answerer: String, foot: CGSize)?
    private var closing = false
    private var moving: NSObjectProtocol?

    init(host: NSView) {
        self.host = host
        hanging.content = view
        hanging.coversLightGlass = true
        hanging.ignoresPointer = true
        hanging.onChange = { [weak self] in self?.changed() }
    }

    /// The popover's window, once it has been shown.
    private var window: NSWindow? { view.window }

    /// The body, in global top-left points, or nil while its words are out of sight.
    var globalFrame: CGRect? {
        !closing && !hanging.isHidden && hanging.alpha > 0.5 && hanging.isReadable ? hanging.body : nil
    }

    /// Lays `panel` over the popover as a child of its window, so the panel takes the popover's
    /// layer: a window raised over the answer covers both, and the panel moves with it.
    func carry(_ panel: NSWindow) {
        guard let window, panel.parent !== window else { return }
        panel.level = window.level
        window.addChildWindow(panel, ordered: .above)
    }

    /// Shows `mark`'s words hung from `rect`, in the host view's coordinates, on `place`'s edge, or
    /// moves it there and updates its words. `appearing`, it grows out of its mark. Else it comes up whole.
    func show(_ mark: Mark, place: PopoverPlace, at rect: CGRect, appearing: Bool) {
        guard case .text(let text) = mark.geometry, let host, !closing else { return }
        let motion = Settings.shared.motionScale
        let answerer = ReplyContent.name(agent: mark.agentName, answerer: mark.answerer)
        let layout = ReplyContent.layout(text.text, quote: mark.quote, notice: mark.notice, answerer: answerer, foot: place.foot)
        let size = layout.size
        let next = (text: text.text, quote: mark.quote, notice: mark.notice, agent: mark.agentName, answerer: answerer, foot: place.foot)
        if shown.map({ $0 != next }) ?? true {
            view.show(text.text, agent: mark.agentName, answerer: answerer, quote: mark.quote, notice: mark.notice, layout: layout,
                      fade: shown == nil ? 0 : Self.wordsFade * motion)
            shown = next
        }
        let isUp = hanging.isShown
        guard isUp || host.window?.isVisible == true else { return }
        hanging.resize(to: size, over: isUp ? growTime(to: size) * motion : 0)
        hanging.hang(from: host, at: rect, place: place, animated: isUp)
        if !isUp {
            watchWindow()
            hanging.open(animated: appearing)
        }
        placeLight()
    }

    var isAboutToGrow: Bool { hanging.isAboutToGrow }

    /// The time AppKit takes for the same change of a window's size.
    private func growTime(to size: CGSize) -> CFTimeInterval {
        var frame = hanging.panel.frame
        frame.size.width += size.width - hanging.size.width
        frame.size.height += size.height - hanging.size.height
        return hanging.panel.animationResizeTime(frame)
    }

    /// Tells the answer's panels when its window moves with the window it hangs from.
    private func watchWindow() {
        guard let window, moving == nil else { return }
        moving = NotificationCenter.default.addObserver(forName: NSWindow.didMoveNotification, object: window, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.changed() }
        }
    }

    private func changed() {
        NotificationCenter.default.post(name: .liveReplyChanged, object: nil)
        if !closing { placeLight() }
    }

    /// Whether the reply carries the thinking light, as the marks it answers do while the agent works.
    func think(_ on: Bool) {
        placeLight()
        // One that comes up lit takes over from the note, whose light was already on.
        view.light.think(on, fades: hanging.isShown)
    }

    private func placeLight() {
        guard let body = hanging.body, let edge = hanging.side, let at = hanging.hungFrom else { return }
        let dark = view.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        view.light.place(CGRect(origin: .zero, size: body.size), start: RimLight.start(of: body, hungFrom: at, edge: edge), dark: dark)
    }

    /// Keeps it on the screen after its mark moved with a window (`HangingPopover.keepOnScreen`).
    func keepOnScreen(clearOf obstacles: @escaping () -> [CGRect]) {
        guard !closing else { return }
        hanging.keepOnScreen(clearOf: obstacles)
    }

    /// Out of sight while a window of its mark's app lies over it (`HangingPopover.hide`), unless the person types in
    /// the field under it.
    func hide(under over: HangingPopover.Over, now: CFTimeInterval) {
        guard !closing else { return }
        let inUse = window?.childWindows?.contains(where: \.isKeyWindow) == true
        guard hanging.hide(under: over, inUse: inUse, now: now) else { return }
        NotificationCenter.default.post(name: .liveReplyChanged, object: nil)
    }

    func fade(to target: CGFloat, duration: CFTimeInterval) {
        guard target != hanging.alpha else { return }
        hanging.fade(to: target, duration: duration)
        NotificationCenter.default.post(name: .liveReplyChanged, object: nil)
    }

    /// Shrinks back into its mark after `delay`, and goes.
    func close(after delay: CFTimeInterval = 0) {
        guard !closing else { return }
        closing = true
        moving.map(NotificationCenter.default.removeObserver)
        hanging.onChange = nil
        hanging.close(after: delay)
        NotificationCenter.default.post(name: .liveReplyChanged, object: nil)
    }

    /// How long the words take to cross-fade when they change, at full motion.
    static let wordsFade: CFTimeInterval = 0.2
}
