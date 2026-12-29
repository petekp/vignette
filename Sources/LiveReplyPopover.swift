import AppKit

extension Notification.Name {
    /// A reply's popover moved, changed size, or faded in or out: the × and the actions laid over it follow.
    static let liveReplyChanged = Notification.Name("LiveReplyChanged")
}

/// A reply shown as a popover from a view of the overlay it is drawn on. It holds only words: its
/// window lets every click through, as a note on the overlay does, and the answer's × and actions
/// are panels of their own, children of its window (`carry`). A button inside it would take the person's keys on
/// macOS 15.
@MainActor
final class ReplyPopover {
    private let hanging = HangingPopover()
    private var popover: NSPopover { hanging.popover }
    private let view = ReplyView(frame: .zero)
    private weak var host: NSView?
    private var shown: (text: String, quote: String?, notice: String?, agent: String?, answerer: String, foot: CGSize)?
    private var closing = false
    private var watching: [NSObjectProtocol] = []

    init(host: NSView) {
        self.host = host
        let controller = NSViewController()
        controller.view = view
        popover.contentViewController = controller
    }

    /// The popover's window, once it has been shown.
    private var window: NSWindow? { view.window }

    /// The body, in global top-left points, or nil while it is not up or faded out.
    var globalFrame: CGRect? {
        guard popover.isShown, !closing, !hanging.isHidden, hanging.alpha > 0.5, let window else { return nil }
        return StateReport.flipped(window.convertToScreen(view.convert(view.bounds, to: nil)))
    }

    /// Lays `panel` over the popover as a child of its window, so the panel takes the popover's
    /// layer: a window raised over the answer covers both, and the panel moves with it.
    func carry(_ panel: NSWindow) {
        guard let window, panel.parent !== window else { return }
        panel.level = window.level
        window.addChildWindow(panel, ordered: .above)
    }

    /// Shows `mark`'s words hung from `rect`, in the host view's coordinates, on `place`'s edge, or
    /// moves it there and updates its words. `appearing` lets AppKit animate it in.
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
        if popover.isShown {
            grow(to: size, motion: motion)
            hanging.hang(from: host, at: rect, place: place, animated: true)
            placeLight()
            return
        }
        guard host.window?.isVisible == true else { return }
        stopGrowing()
        popover.animates = appearing && motion > 0
        popover.contentSize = size
        view.frame = CGRect(origin: .zero, size: size)
        hanging.hang(from: host, at: rect, place: place, animated: false)
        placeLight()
        watchWindow()
        NotificationCenter.default.post(name: .liveReplyChanged, object: nil)
    }

    /// The size it is growing or shrinking to.
    private var growingTo: CGSize?
    /// It has a new size to grow to, and its first step comes with the next refresh.
    private(set) var isAboutToGrow = false
    private lazy var width = Tween(initial: 0) { [weak self] _ in self?.applySize() }
    private lazy var height = Tween(initial: 0) { [weak self] _ in self?.applySize() }

    /// Sizes it round its words on a spring, in the time AppKit takes for the same change. With NSPopover's own
    /// `animates` on, a new `contentSize` holds the main thread until the window has that size.
    private func grow(to size: CGSize, motion: Double) {
        let now = popover.contentSize
        guard let window, size != growingTo ?? now else { return }
        popover.animates = false
        if growingTo == nil {
            width.set(now.width)
            height.set(now.height)
        }
        let begins = growingTo == nil || isAboutToGrow
        growingTo = size
        var frame = window.frame
        frame.size.width += size.width - now.width
        frame.size.height += size.height - now.height
        let duration = window.animationResizeTime(frame) * motion
        let settled = { [weak self] in
            guard let self, width.value == size.width, height.value == size.height, growingTo == size else { return }
            growingTo = nil
            isAboutToGrow = false
            // A change too small to move the window's edge posts nothing on the way.
            NotificationCenter.default.post(name: .liveReplyChanged, object: nil)
        }
        width.animate(to: size.width, duration: duration, completion: settled)
        height.animate(to: size.height, duration: duration, completion: settled)
        isAboutToGrow = begins && growingTo != nil
    }

    private func applySize() {
        guard growingTo != nil else { return }
        isAboutToGrow = false
        let size = CGSize(width: width.value, height: height.value)
        if popover.contentSize != size { popover.contentSize = size }
    }

    /// Gives it the size it was growing to at once, so its words fit while it fades.
    private func finishGrowing() {
        if let growingTo { popover.contentSize = growingTo }
        stopGrowing()
    }

    private func stopGrowing() {
        growingTo = nil
        isAboutToGrow = false
        width.stop()
        height.stop()
    }

    /// Its window, each time AppKit shows it: it lets every click through and tells the answer's panels
    /// when it moves.
    private func watchWindow() {
        if let window {
            window.ignoresMouseEvents = true
            watching.forEach(NotificationCenter.default.removeObserver)
            watching = [NSWindow.didMoveNotification, NSWindow.didResizeNotification].map { name in
                NotificationCenter.default.addObserver(forName: name, object: window, queue: .main) { [weak self] _ in
                    NotificationCenter.default.post(name: .liveReplyChanged, object: nil)
                    MainActor.assumeIsolated { self?.placeLight() }
                }
            }
            // Run as the window becomes key, so its glass never draws as key.
            watching.append(NotificationCenter.default.addObserver(forName: NSWindow.didBecomeKeyNotification, object: window, queue: nil) { [weak window] _ in
                MainActor.assumeIsolated { window.map(Self.letGoOfKeys) }
            })
        }
    }

    /// A popover's window can be key, and macOS makes it key when a panel of Vignette's that held the
    /// keys, such as the reply field's, closes, though Vignette had let go of them: the keys would stay
    /// with Vignette, and the glass turns light. Nothing in the reply takes keys, so it lets go at
    /// once, and resigning redraws the glass.
    private static func letGoOfKeys(_ window: NSWindow) {
        let annotator = NSApp.windows.first { $0 is AnnotationWindow }
        if NSApp.isActive, TypingKeeper.shared.isWatching, let annotator {
            Log.write("[live-ink] reply let go of the keys to the annotator")
            let field = TypingKeeper.shared.justLeft
            DispatchQueue.main.async { if let field { field.takeKeysBack() } else { annotator.makeKey() } }
            return
        }
        Log.write("[live-ink] reply let go of the keys")
        FocusReturn.shared.restore(reason: "live ink reply")
        window.resignKey()
    }

    /// Whether the reply carries the thinking light, as the marks it answers do while the agent works.
    func think(_ on: Bool) {
        placeLight()
        // One that comes up lit takes over from the note, whose light was already on.
        view.light.think(on, fades: popover.isShown)
    }

    private func placeLight() {
        guard let window, let edge = hanging.side, let at = hanging.hungFrom else { return }
        let body = StateReport.flipped(window.convertToScreen(view.convert(view.bounds, to: nil)))
        let dark = view.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        view.light.place(view.bounds, start: RimLight.start(of: body, hungFrom: at, edge: edge), dark: dark)
    }

    /// Keeps it on the screen after its mark moved with a window (`HangingPopover.keepOnScreen`).
    func keepOnScreen(clearOf obstacles: @escaping () -> [CGRect]) {
        guard !closing else { return }
        hanging.keepOnScreen(clearOf: obstacles)
    }

    /// Out of sight while a window of its mark's app lies over it (`HangingPopover.hide`), unless the person types in
    /// the field under it.
    func hide(under frames: [CGRect], keepingHidden: Bool, now: CFTimeInterval) {
        guard !closing else { return }
        let inUse = window?.childWindows?.contains(where: \.isKeyWindow) == true
        guard hanging.hide(under: frames, inUse: inUse, keepingHidden: keepingHidden, now: now) else { return }
        NotificationCenter.default.post(name: .liveReplyChanged, object: nil)
    }

    func fade(to target: CGFloat, duration: CFTimeInterval) {
        guard target != hanging.alpha else { return }
        if hanging.fade(to: target, duration: duration) { watchWindow() }
        NotificationCenter.default.post(name: .liveReplyChanged, object: nil)
    }

    func close(after delay: CFTimeInterval = 0, fade: CFTimeInterval) {
        guard !closing else { return }
        closing = true
        hanging.stop()
        finishGrowing()
        watching.forEach(NotificationCenter.default.removeObserver)
        watching = []
        NotificationCenter.default.post(name: .liveReplyChanged, object: nil)
        let popover = popover
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let window = self?.window, fade > 0 else { popover.animates = false; popover.close(); return }
            NSAnimationContext.runAnimationGroup({ context in
                context.duration = fade
                context.timingFunction = CAMediaTimingFunction(name: .easeIn)
                window.animator().alphaValue = 0
            }, completionHandler: {
                MainActor.assumeIsolated {
                    popover.animates = false
                    popover.close()
                }
            })
        }
    }

    /// How long the words take to cross-fade when they change, at full motion.
    static let wordsFade: CFTimeInterval = 0.2
}
