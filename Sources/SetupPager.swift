import AppKit
import Combine
import SwiftUI

/// Setup's pages, each a hosted view of its own, sliding one beside the next.
///
/// SwiftUI takes longer than a frame to build a page, and as long again to bring a built one into a
/// window. So the pager builds every page as it joins the window, before the window shows, and keeps
/// them hidden. A page change shows one, and Core Animation alone draws it sliding: the views stay
/// where they are, since SwiftUI and AppKit go over all a view holds when it moves.
@MainActor
final class SetupPager: NSView {
    private let model: SetupModel
    private var hosts: [SetupModel.Page: SetupPageHost] = [:]
    private var shown: SetupModel.Page?
    /// How many slides have begun. The pages that went are put away once the last of them ends.
    private var slides = 0

    init(model: SetupModel) {
        self.model = model
        super.init(frame: NSRect(origin: .zero, size: SetupView.pageSize))
        wantsLayer = true
        clipsToBounds = true
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override var isFlipped: Bool { true }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard window != nil else { return }
        for page in SetupModel.pages(scope: model.scope, usesLiveInk: true, readsExtras: model.seen.accessibility.isOptional, hasAgents: true) {
            host(for: page).layoutSubtreeIfNeeded()
        }
        if let shown { setShown(shown) }
    }

    /// Leaving the window stops what the pages run, while they are still there to stop it.
    override func viewWillMove(toWindow newWindow: NSWindow?) {
        super.viewWillMove(toWindow: newWindow)
        if newWindow == nil { hosts.values.forEach { $0.state.isShown = false } }
    }

    /// Slides `page` in from the trailing side when `forward`, from the leading side otherwise, and
    /// the page before it out at the other. `duration` 0 swaps them at once.
    func show(_ page: SetupModel.Page, forward: Bool, duration: Double) {
        guard page != shown else { return }
        let before = shown
        shown = page
        let width = SetupView.pageSize.width, side = forward ? width : -width
        let coming = host(for: page)
        let start = coming.isHidden ? side : 0
        coming.isHidden = false
        coming.slide(from: start, to: 0, duration: before == nil ? 0 : duration)
        coming.isUp = true
        setShown(page)
        guard let before else { return }
        let going = host(for: before)
        going.slide(to: -side, duration: duration)
        going.isUp = false
        slides += 1
        let number = slides
        guard duration > 0 else { return putAway() }
        DispatchQueue.main.asyncAfter(deadline: .now() + SetupView.settles(duration)) { [weak self] in
            guard let self, self.slides == number else { return }
            self.putAway()
        }
    }

    /// Hides every page but the one shown, with nothing sliding. Each stops what it runs first, since
    /// the ink it leaves for its next time on the screen draws only on a page that is not hidden.
    private func putAway() {
        for (page, host) in hosts where page != shown && !host.isHidden {
            host.state.isShown = false
            host.isHidden = true
            host.stay()
        }
        if let shown { hosts[shown]?.hearOfPointer() }
    }

    private func host(for page: SetupModel.Page) -> SetupPageHost {
        if let host = hosts[page] { return host }
        let host = SetupPageHost(page: SetupPage(shows: page, model: model))
        host.frame = NSRect(origin: .zero, size: SetupView.pageSize)
        host.isHidden = true
        hosts[page] = host
        addSubview(host)
        return host
    }

    /// Tells a page whether it is on the screen, a turn later, so that what it starts adds nothing to
    /// the turn that starts the slide.
    private func setShown(_ page: SetupModel.Page) {
        DispatchQueue.main.async { [weak self] in
            guard let self, self.window != nil, let host = self.hosts[page] else { return }
            host.state.isShown = !host.isHidden
        }
    }
}

/// One part of setup's window, a page or a button, built before it is needed. Only while it is up
/// does it take presses and key equivalents, and is it there for VoiceOver.
class SetupHost: NSHostingView<AnyView> {
    var isUp = false

    required init(rootView: AnyView) {
        super.init(rootView: rootView)
        safeAreaRegions = []
        wantsLayer = true
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func hitTest(_ point: NSPoint) -> NSView? { isUp ? super.hitTest(point) : nil }
    override func performKeyEquivalent(with event: NSEvent) -> Bool { isUp && super.performKeyEquivalent(with: event) }
    override func isAccessibilityHidden() -> Bool { !isUp || super.isAccessibilityHidden() }
}

/// Whether a page is on the screen: setup is on it, or it is still sliding out.
@MainActor
final class SetupPageState {
    var isShown = false {
        didSet { if isShown != oldValue { shown.send(isShown) } }
    }
    let shown = PassthroughSubject<Bool, Never>()
}

final class SetupPageHost: SetupHost {
    let shows: SetupModel.Page
    let state = SetupPageState()
    /// How far from its view the page is drawn, or will be once its slides end.
    private(set) var offset: CGFloat = 0

    init(page: SetupPage) {
        shows = page.shows
        super.init(rootView: AnyView(page.environment(\.setupPageState, state)))
        sizingOptions = []
    }

    required init(rootView: AnyView) { fatalError("not used") }
    required init?(coder: NSCoder) { fatalError("not used") }

    /// Draws the page sliding to `x` from its view, on from where it is bound for now, or from `start`
    /// when it was hidden. The springs of a page turned round add up, and springs of one length add up
    /// to the one spring that kept its velocity as it turned. `duration` 0 draws it where its view is.
    func slide(from start: CGFloat = 0, to x: CGFloat, duration: Double) {
        guard duration > 0 else { return stay() }
        isSliding = true
        takesPressesAt = CACurrentMediaTime() + Anim.settle(duration, distance: SetupView.pageSize.width, within: Self.nearlyThere)
        let spring = CASpringAnimation(perceptualDuration: duration, bounce: 0)
        spring.keyPath = "position.x"
        spring.isAdditive = true
        spring.fromValue = start
        spring.toValue = x - offset
        // Held at its end, so it runs on until its end is the place itself: at `settlingDuration` it is
        // still a third of a point off, which would blur the page's words.
        spring.duration = 3 * duration
        spring.fillMode = .forwards
        spring.isRemovedOnCompletion = false
        layer?.add(spring, forKey: nil)
        offset = x
    }

    /// Draws the page where its view is.
    func stay() {
        layer?.removeAllAnimations()
        offset = 0
        isSliding = false
        takesPressesAt = 0
        missedEntries = []
        missedMove = nil
    }

    /// How far from its place a page may still be drawn and take a press meant for what is under
    /// the pointer.
    private static let nearlyThere: CGFloat = 10

    /// Told by the clock: in the turn that starts a slide the page still reads as drawn in its place,
    /// and AppKit asks it then for the pointer's shape.
    private var takesPressesAt: CFTimeInterval = 0

    override func hitTest(_ point: NSPoint) -> NSView? {
        CACurrentMediaTime() >= takesPressesAt ? super.hitTest(point) : nil
    }

    // SwiftUI goes over all a page holds when the pointer comes onto it, so a page hears of the
    // pointer once its slide has ended.
    private var isSliding = false
    private var missedEntries: [NSEvent] = []
    private var missedMove: NSEvent?

    override func mouseEntered(with event: NSEvent) {
        if isSliding { missedEntries.append(event) } else { super.mouseEntered(with: event) }
    }

    override func mouseMoved(with event: NSEvent) {
        if isSliding { missedMove = event } else { super.mouseMoved(with: event) }
    }

    override func mouseExited(with event: NSEvent) {
        missedMove = nil
        let missed = missedEntries.firstIndex { $0.trackingNumber == event.trackingNumber }
        if let missed { missedEntries.remove(at: missed) } else { super.mouseExited(with: event) }
    }

    /// The slide has ended: the page hears of a pointer that came onto it meanwhile, and where it is now.
    func hearOfPointer() {
        isSliding = false
        let entries = missedEntries, move = missedMove
        missedEntries = []
        missedMove = nil
        entries.forEach { super.mouseEntered(with: $0) }
        if let move { super.mouseMoved(with: move) }
    }
}

// MARK: What a page starts and stops

private struct SetupPageStateKey: EnvironmentKey {
    static let defaultValue: SetupPageState? = nil
}

extension EnvironmentValues {
    var setupPageState: SetupPageState? {
        get { self[SetupPageStateKey.self] }
        set { self[SetupPageStateKey.self] = newValue }
    }
}

extension View {
    /// `onAppear` and `onDisappear` for what may be on a page of setup. Every page of setup is in
    /// the window all along, so there `start` runs as the page comes in and `stop` once it is out.
    func whileShown(start: @escaping () -> Void, stop: @escaping () -> Void = {}) -> some View {
        modifier(WhileShown(start: start, stop: stop))
    }
}

private struct WhileShown: ViewModifier {
    @Environment(\.setupPageState) private var page
    let start: () -> Void
    let stop: () -> Void

    func body(content: Content) -> some View {
        content
            .onAppear { if page?.isShown ?? true { start() } }
            .onDisappear { if page?.isShown ?? true { stop() } }
            .onReceive(page?.shown ?? PassthroughSubject()) { $0 ? start() : stop() }
    }
}
