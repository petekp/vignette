import AppKit
import Combine
import SwiftUI

/// What setup's window holds: the pages, and the buttons under them. A plain view and not a SwiftUI
/// one, since SwiftUI goes over all it holds when any of it changes, which takes longer than a frame.
@MainActor
final class SetupView: NSView {
    static let width: CGFloat = 480
    /// One height for every page, so the buttons along the bottom never move between pages.
    static let height: CGFloat = 470
    static let windowStyle: NSWindow.StyleMask = [.titled, .closable, .fullSizeContentView]
    /// The room over the pages for the window's own buttons.
    private static let titleBar = NSWindow.frameRect(forContentRect: .zero, styleMask: [.titled, .closable]).height
    /// The room above the buttons, which each page is laid out in.
    static let pageSize = CGSize(width: width, height: height - SetupButtons.height)

    /// How long a page takes to slide in at full motion.
    static let slide = 0.45
    static var slideDuration: Double { slide * Settings.shared.motionScale }
    static var spring: Animation { Anim.spring(slideDuration) }
    /// When a page that slides for `duration` is in its place.
    static func settles(_ duration: Double) -> Double { Anim.settle(duration, distance: width, within: 0.5) }

    private let model: SetupModel
    private let pager: SetupPager
    private let buttons: SetupButtons
    /// Closing flies the window into the icon and points at it. With no icon to point at, the last
    /// page says where the settings are instead.
    private let note = SetupHost(rootView: AnyView(
        Text("\(Identity.name)'s icon isn't showing in the menu bar. To get back to its settings, open \(Identity.name) again.")
            .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .frame(width: 400).padding(.bottom, 12)))
    private var changes: AnyCancellable?

    init(model: SetupModel) {
        self.model = model
        pager = SetupPager(model: model)
        buttons = SetupButtons(model: model)
        super.init(frame: NSRect(x: 0, y: 0, width: Self.width, height: Self.height + Self.titleBar))
        wantsLayer = true
        addSubview(pager)
        note.placeHidden(in: self, y: SetupButtons.height, height: note.fittingSize.height) { (Self.width - $0) / 2 }
        addSubview(buttons)
        addSubview(NSHostingView(rootView: SetupListener(model: model)))
        update(duration: 0)
        model.turned = { [weak self] in self?.update(duration: Self.slideDuration) }
        // Each of these says it is about to change, so the buttons are chosen a turn later.
        changes = Publishers.Merge3(model.objectWillChange, Settings.shared.objectWillChange, model.callbacks.responders.objectWillChange)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in MainActor.assumeIsolated { self?.update(duration: Self.slideDuration) } }
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        // Not a look: the model read the conditions as it opened.
        if window != nil { model.pointGuide() }
    }

    private func update(duration: Double) {
        showNote(model.isLast && !model.seen.menuBarIconVisible, duration: duration)
        pager.show(model.page, forward: model.forward, duration: duration)
        buttons.show(SetupButtons.Shows(hasBack: model.index > 0, answer: answer, step: model.stepIndex, steps: model.steps.count),
                     duration: duration)
    }

    private var answer: SetupButtons.Answer {
        model.page == .liveInk ? .liveInk : .next(title: model.isLast ? "Done" : "Continue", isDefault: model.pageIsDone)
    }

    /// The note takes its room from the pages at once.
    private func showNote(_ shows: Bool, duration: Double) {
        note.fade(up: shows, duration: duration)
        let under = SetupButtons.height + (shows ? note.frame.height : 0)
        pager.frame = NSRect(x: 0, y: under, width: Self.width, height: Self.height - under)
    }
}

/// What setup hears while its window is up.
private struct SetupListener: View {
    let model: SetupModel
    @ObservedObject private var settings = Settings.shared
    /// Neither the grants nor macOS's folder prompt announce their answers, so the window looks.
    private let poll = Timer.publish(every: 0.5, on: .main, in: .common).autoconnect()

    init(model: SetupModel) { self.model = model }

    var body: some View {
        Color.clear.frame(width: 0, height: 0).accessibilityHidden(true)
            .onReceive(poll) { _ in model.poll() }
            .onReceive(NotificationCenter.default.publisher(for: .hotKeyFired)) { _ in model.fires += 1 }
            .answersHolds(Binding { model.banter } set: { model.banter = $0 },
                          rowReady: { model.page == .shortcut && model.pageIsDone && model.seen.hasScreenshots },
                          moveOn: model.next)
            .onChange(of: settings.data.recentHotkey) { model.fires = 0; model.banter.shortcutChanged() }
    }
}
