import AppKit
import Combine
import SwiftUI

extension Notification.Name {
    /// Posted when the recent-stack shortcut fires. The setup window is the only listener: it is
    /// how "try it" learns that the user's own hand worked, rather than that the stack appeared,
    /// which it does not on a Mac with no screenshots yet.
    static let hotKeyFired = Notification.Name("\(Identity.bundleID).hotkey.fired")
    /// Posted when the shortcut is held and lifts the newest screenshot into the editor.
    static let hotKeyHeld = Notification.Name("\(Identity.bundleID).hotkey.held")
}

/// The window a first launch opens: a page per step. Welcome, with the folder permission when macOS
/// protects the folder; the shortcut, with the Accessibility permission the double tap needs; and
/// the plugin, for each coding agent on this Mac.
///
/// It exists because of what the permissions cost. macOS gives an app few chances at each dialog,
/// and one raised during launch, before the user has seen the app, spends the chance on a question
/// nobody asked. Here each dialog answers a row that says why it is needed.
@MainActor
final class SetupWindowController: NSObject, NSWindowDelegate {
    private let settings = Settings.shared
    private var window: NSWindow?
    private var model: SetupModel?
    /// Set when the app starts to quit. AppKit closes the window after `applicationWillTerminate`,
    /// and a quit is not an answer: nothing the window would apply on closing is applied.
    var quitting = false

    /// Whether a first launch should open this. Recorded as done when the window closes rather than
    /// when it opens, so a launch quit part way through asks again.
    ///
    /// The permissions it asks for belong to this Mac, and a settings.json synced from another Mac
    /// through dotfiles says `done` too. So this Mac keeps its own record in the app's defaults,
    /// which also stands in for a file that cannot be written. A setup finished before that record
    /// existed left the file's `done` and, from every launch, the Application Support folder. A test
    /// launch has only its scratch file to go by.
    var isUnasked: Bool {
        if Launch.isTest { return settings.data.setupChoice == .unasked }
        if Identity.defaults.bool(forKey: SetupWindowController.doneOnThisMacKey) { return false }
        return !(settings.data.setupChoice == .done && launchedHereBefore)
    }

    private static let doneOnThisMacKey = "setupDoneOnThisMac"
    /// Read before this launch creates the folder.
    private let launchedHereBefore = FileManager.default.fileExists(atPath: Identity.applicationSupportURL.path)

    /// Setup for a first launch, which records what it was told when it closes.
    func show(callbacks: Callbacks) {
        var callbacks = callbacks
        callbacks.choseLiveInk = { use in Settings.shared.update { $0.liveInk = use } }
        // macOS asks to quit and reopen, and the next launch's setup opens on live ink's permissions.
        // The new grant comes with macOS's window picker question again.
        callbacks.askedForScreenRecording = {
            SetupModel.returnsToLiveInkSetup = true
            PickerQuestion.forget()
        }
        callbacks.closed = { [weak self] model in self?.record(model) }
        if reopensOnLiveInk { Log.write("[setup] reopened on live ink's permissions") }
        open(callbacks: callbacks, scope: .whole, start: reopensOnLiveInk ? .liveInkSetup : .welcome)
    }

    /// Setup opens on live ink's permissions, after Screen Recording's Quit & Reopen.
    var reopensOnLiveInk: Bool { settings.data.liveInk && SetupModel.returnsToLiveInkSetup }

    /// Setup will ask for the watch folder: the welcome page, which asks, shows before any later page.
    var asksForFolder: Bool { isUnasked && !reopensOnLiveInk }

    /// Setup as a new person sees it, for the Setup Lab (`vignette://setup-lab`, needs `debug`), in
    /// the window it answers. The lab's callbacks record nothing. `place` puts the window where it
    /// opens, beside the lab.
    func run(callbacks: Callbacks, scope: SetupModel.Scope, start: SetupModel.Page, place: @escaping (NSWindow) -> Void) -> NSWindow {
        open(callbacks: callbacks, scope: scope, start: start, place: place)
    }

    /// `place` is a test run's: it puts the window where it opens, and the window fades in, since it
    /// opens over whatever is on the screen.
    @discardableResult
    private func open(callbacks: Callbacks, scope: SetupModel.Scope, start: SetupModel.Page,
                      place: ((NSWindow) -> Void)? = nil) -> NSWindow {
        if let win = window {
            win.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return win
        }
        let model = SetupModel(callbacks: callbacks, scope: scope, start: start)
        model.granted = { [weak self] in self?.granted() }
        model.folderAnswered = { [weak self] access in self?.folderAnswered(access) }
        // Open System Settings, one of the question's answers, covers this window.
        model.pickerAnswered = { [weak self] in self?.comeBack() }
        model.dropFocus = { [weak self] in self?.window?.makeFirstResponder(nil) }
        // Not `performClose`: it shows the close button pressed while it simulates the click, and
        // the intro's picture of the window would carry that pressed button into the menu bar.
        model.done = { [weak self] in
            guard let self, let window = self.window, self.windowShouldClose(window) else { return }
            window.close()
        }
        self.model = model
        let view = SetupView(model: model)
        // A welcome window rather than a form: no title bar across the top, and the app's icon and
        // name inside instead. The title still names the window for VoiceOver and Mission Control.
        let win = NSWindow(contentRect: view.frame, styleMask: SetupView.windowStyle, backing: .buffered, defer: false)
        win.contentView = view
        win.titlebarAppearsTransparent = true
        win.titleVisibility = .hidden
        win.isMovableByWindowBackground = true
        win.title = "Welcome to \(Identity.name)"
        win.isReleasedWhenClosed = false
        win.delegate = self
        win.center()
        place?(win)
        window = win
        let area = model.seen.protectedArea
        Log.write("[setup] shown\(place != nil ? " test pages=\(scope) start=\(model.page)" : "") folder=\(area.map { "\"\($0)\"" } ?? "none") agents=\(model.agents.count)")
        let fades = place != nil && settings.motionScale > 0
        if fades { win.alphaValue = 0 }
        win.makeKeyAndOrderFront(nil)
        if fades {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.25 * settings.motionScale
                win.animator().alphaValue = 1
            }
        }
        // A window asking for a permission has to be the frontmost thing, or the dialog it raises
        // arrives behind whatever the user was doing.
        NSApp.activate(ignoringOtherApps: true)
        return win
    }

    /// Brings the window forward while it is open, for a reopen of the app during setup.
    func bringToFront() -> Bool {
        guard let window, window.isVisible else { return false }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        return true
    }

    /// The grant is made in System Settings, which leaves this window behind it. What comes next,
    /// trying the keys, is asked here, so the window comes back.
    private func granted() {
        Log.write("[setup] Accessibility granted")
        comeBack()
    }

    /// macOS's folder prompt takes the focus, and answering it hands the focus to the app that had
    /// it before Vignette, which covers this window. Vignette has no Dock icon to bring it back by.
    private func folderAnswered(_ access: FolderAccess) {
        Log.write("[setup] folder \(access == .granted ? "granted" : "refused") active=\(NSApp.isActive)")
        comeBack()
    }

    private func comeBack() {
        guard model != nil else { return }   // closed: a grant made later must not reopen it
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    /// Closing is where the menu bar icon is introduced: the window flies into it, and closes once
    /// its picture covers it (`MenuBarIntro`). A second close while that waits changes nothing.
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        guard !quitting, let model else { return true }
        if introducing { return false }
        introducing = model.callbacks.introduceMenuBar(sender, model.seen, model.usesLiveInk, { sender.close() }) {}
        return !introducing
    }

    private var introducing = false
    /// Registers the login item as the setting asks. Setup's close calls it whether or not the switch
    /// moved, since the launch left the login item alone while setup was unasked.
    var applyLoginItem: () -> Void = {}

    func windowWillClose(_ notification: Notification) {
        guard let model else { return }
        model.inkPlayer.stop()
        model.applyLiveInkChoice()
        model.callbacks.closed(model)
        self.model = nil
        // The view's poll would otherwise keep running in the closed window. Let go after this
        // turn, since AppKit is still closing the window.
        DispatchQueue.main.async {
            self.window?.contentView = nil
            self.window = nil
        }
    }

    /// Records setup as done and applies the switches the window shows, unless the app is quitting.
    private func record(_ model: SetupModel) {
        if quitting {
            Log.write("[setup] quit before it was done; asks again at the next launch")
            return
        }
        // Vignette can't work without the folder, so a window closed before it asked asks now.
        if model.seen.folder == .ask { model.callbacks.askFolder() }
        settings.update { model.record(in: &$0) }
        Identity.defaults.set(true, forKey: SetupWindowController.doneOnThisMacKey)
        SetupModel.returnsToLiveInkSetup = false
        // The plugin is installed only for someone who saw the page offering it. Closed earlier, the
        // offer is left unmade, and the next launch makes it in the Settings window.
        var skill = "not-offered"
        if model.sawAgents {
            let roots = model.agents.filter { !$0.installed && model.chosen.contains($0.root) }.map(\.root)
            if !roots.isEmpty { model.callbacks.installAgentPlugin(roots) }
            // An install brings Claude Code's permission with it (`AppDelegate.turnOnAgents`); a plugin
            // already in gets it here, since nothing is installed for it.
            if let claude = model.claude, claude.installed { ClaudeReadRule.apply(true, in: claude.root) }
            settings.update { $0.agentSkill = AgentSkill.off.rawValue }
            skill = roots.isEmpty ? "none" : roots.map(\.lastPathComponent).joined(separator: ",")
        }
        Log.write("[setup] done hotkey=\(settings.data.recentHotkey) trusted=\(ModifierTap.trusted(prompt: false)) launchAtLogin=\(settings.data.launchAtLogin) skill=\(skill)")
        applyLoginItem()
        DispatchQueue.main.async { FocusReturn.shared.restore(reason: "setup closed") }
    }
}

/// The page shown, and what the window hands back when it closes.
@MainActor
final class SetupModel: ObservableObject {
    /// `liveInkSetup`, live ink's permissions, follows Use Live Ink on the live ink page and shares its dot.
    enum Page { case welcome, shortcut, liveInk, liveInkSetup, agents }
    /// Which pages the window holds: all of setup, or live ink's pages alone, to try them.
    enum Scope { case whole, liveInk }

    /// The conditions as the last look found them.
    @Published private(set) var seen: SetupConditions
    @Published private(set) var agents: [AgentPluginStatus]
    let callbacks: SetupWindowController.Callbacks
    var granted: () -> Void = {}
    var folderAnswered: (FolderAccess) -> Void = { _ in }
    var pickerAnswered: () -> Void = {}
    var done: () -> Void = {}
    let scope: Scope
    /// The live ink page's demo, kept here so going back to the page shows where it rested.
    let inkPlayer = SetupInkPlayer()
    let inkGuide = SetupInkGuide()
    /// Where setup is among its pages. Not published: every page is in the window, and SwiftUI would go
    /// over each of them as a slide starts. The window hears it through `turned`.
    private(set) var page = Page.welcome
    /// Whether the last move was forward, which decides the side the pages slide to.
    private(set) var forward = true
    /// Use Live Ink was pressed, which brings in the page for its permissions.
    private(set) var usesLiveInk = false
    var turned: () -> Void = {}
    /// Open at login. Saved with setup's other choices when the window closes (`record`).
    @Published var launchAtLogin: Bool
    private let launchAtLoginAtOpen: Bool
    /// The switch's value when the person moved it here, or nil. The Settings window's switch is
    /// reachable while setup is up and saves at once, so setup saves only a change of its own.
    var launchAtLoginChoice: Bool? { launchAtLogin == launchAtLoginAtOpen ? nil : launchAtLogin }
    /// Takes the keyboard focus off the window's controls. A focused button that leaves with its page
    /// keeps its focus ring on the screen, at full strength, until it has faded out.
    var dropFocus: () -> Void = {}

    /// The agents whose switch is on. All that can take the plugin to start: the user installed
    /// Vignette to work with them, and a switch they can see is still their choice.
    @Published var chosen: Set<URL>
    /// How many times the shortcut has fired while setup is up; each one presses the keycap again.
    @Published var fires = 0
    @Published var banter = SetupBanter()
    private(set) var sawAgents = false
    /// Whether live ink's page was shown, which makes its offer: a setup closed before it leaves the
    /// offer for the Settings window.
    private(set) var sawLiveInk = false

    /// Opens on `start`, or on the first page when `start` is not among them. Starting on live ink's
    /// permissions is starting after Use Live Ink, as a reopen after asking for Screen Recording does.
    init(callbacks: SetupWindowController.Callbacks, scope: Scope = .whole, start: Page = .welcome) {
        self.callbacks = callbacks
        self.scope = scope
        seen = callbacks.conditions()
        let agents = callbacks.agents()
        self.agents = agents
        launchAtLoginAtOpen = callbacks.launchAtLogin()
        launchAtLogin = launchAtLoginAtOpen
        chosen = Set(agents.filter(\.hasTool).map(\.root))
        usesLiveInk = start == .liveInkSetup
        page = pages.contains(start) ? start : pages[0]
        if page == .agents { sawAgents = true }
        inkPlayer.isUp = page == .liveInk
        changes = callbacks.changes.sink { [weak self] in
            MainActor.assumeIsolated { self?.whenStill { self?.look(includingAgents: true) } }
        }
        reached(page)
    }

    private var changes: AnyCancellable?

    /// Reads the conditions again, and moves a row that changed on setup's spring. The agents are read
    /// too only `includingAgents`, on `Callbacks.changes`: reading them reads files, too much for every
    /// poll. A switch comes on when its agent's tool turns up, as it would have at the start, and goes
    /// off when its tool goes. A window showing the agents page when the last agent goes steps back.
    func look(includingAgents: Bool = false) {
        let before = seen
        let now = callbacks.conditions()
        let agentsNow = includingAgents ? callbacks.agents() : agents
        let agentsChanged = agentsNow != agents
        if now != before || agentsChanged {
            let hadTool = Set(agents.filter(\.hasTool).map(\.root))
            let withTool = Set(agentsNow.filter(\.hasTool).map(\.root))
            withAnimation(SetupView.spring) {
                seen = now
                agents = agentsNow
                chosen.formUnion(withTool.subtracting(hadTool))
                chosen.formIntersection(withTool)
            }
            if agentsChanged, !pages.contains(page), let last = pages.last { show(last, forward: false) }
        }
        if seen.trusted, !before.trusted { granted() }
        if before.pickerQuestion == .waiting, seen.pickerQuestion == .answered { pickerAnswered() }
        pointGuide()
        // After an answer to macOS's prompt, or a change made in System Settings after a refusal.
        // Not from `.ask`: a folder already allowed answers at once, with no prompt to cover us.
        let folder = seen.folder
        if before.folder != .ask, before.folder != folder, folder == .granted || folder == .refused { folderAnswered(folder) }
    }

    /// The window's regular look. While a page slides it leaves the look to the next one.
    func poll() {
        if CACurrentMediaTime() >= stillAt { look() }
    }

    func askFolder() {
        Log.write("[setup] asking for the folder")
        callbacks.askFolder()
        // Asking changes the folder's state at once, so the row shows the prompt coming up now rather
        // than at the next poll.
        look()
    }

    /// Points live ink's guide at the next step, while its page shows, as the agent setup names.
    func pointGuide() {
        guard page == .liveInkSetup else { return }
        let responders = callbacks.responders
        inkGuide.point(at: SetupInkGuide.Pointing(trusted: seen.trusted, screenRecording: seen.screenRecordingSetUp,
                                                  codexSignIn: responders.codexSignInLeft, signingIn: responders.signIn == .waiting),
                       as: responders.namedAgent)
    }

    var claude: AgentPluginStatus? { agents.first { $0.client == .claude } }

    /// Whether Claude Code's plugin is in or its switch is on. Closing the window then also gives it
    /// `ClaudeReadRule`: someone using Vignette with Claude Code wants it to open what they send.
    var claudeOn: Bool { claude.map { $0.installed || chosen.contains($0.root) } ?? false }

    /// Whether Claude Code's switch is on for an install, which leaves the sessions already open
    /// without the plugin until they reload.
    var installsIntoClaude: Bool { claude.map { !$0.installed && chosen.contains($0.root) } ?? false }

    /// Live ink's pages record the offer as made, and ask which agent can answer.
    private func reached(_ page: Page) {
        guard page == .liveInk || page == .liveInkSetup else { return }
        sawLiveInk = true
        whenStill { [weak self, callbacks] in
            callbacks.responders.look()
            self?.pointGuide()
            if self?.page == .liveInk { self?.inkPlayer.letTitleMove() }
        }
    }

    var pages: [Page] {
        Self.pages(scope: scope, usesLiveInk: usesLiveInk, hasAgents: !agents.isEmpty)
    }

    static func pages(scope: Scope, usesLiveInk: Bool, hasAgents: Bool) -> [Page] {
        let liveInk: [Page] = [.liveInk] + (usesLiveInk ? [.liveInkSetup] : [])
        switch scope {
        case .liveInk: return liveInk
        case .whole: return [.welcome, .shortcut] + liveInk + (hasAgents ? [.agents] : [])
        }
    }
    var index: Int { pages.firstIndex(of: page) ?? 0 }
    var isLast: Bool { index == pages.count - 1 }

    /// The steps the page dots stand for: live ink's two pages are one.
    var steps: [Page] { pages.filter { $0 != .liveInkSetup } }
    var stepIndex: Int { steps.firstIndex(of: page == .liveInkSetup ? .liveInk : page) ?? 0 }

    /// The live ink page's answer. Use Live Ink turns it on and goes on to its permissions; Not Now
    /// leaves it off and skips them, and closes the window when no page follows.
    func useLiveInk(_ use: Bool) {
        usesLiveInk = use
        liveInkChoice = use
        Log.write("[setup] live ink \(use ? "used" : "not now")")
        if !use, isLast {
            applyLiveInkChoice()
            return done()
        }
        go(by: 1)
        whenStill { [weak self] in self?.applyLiveInkChoice() }
    }

    private var liveInkChoice: Bool?

    /// Turns live ink on or off as the page's last answer says, if that is still to do. It waits for
    /// the slide, since every page hears the settings change, and closing setup does it at once.
    func applyLiveInkChoice() {
        guard let use = liveInkChoice else { return }
        liveInkChoice = nil
        callbacks.choseLiveInk(use)
    }

    /// When the pages stop moving, on `CACurrentMediaTime`'s clock.
    private var stillAt: CFTimeInterval = 0

    /// Runs `work` once no page is sliding, at once if none is. For what changes the pages, which
    /// SwiftUI takes longer than a frame to draw again.
    private func whenStill(_ work: @escaping () -> Void) {
        let left = stillAt - CACurrentMediaTime()
        guard left > 0 else { return work() }
        DispatchQueue.main.asyncAfter(deadline: .now() + left) { [weak self] in self?.whenStill(work) }
    }

    func go(by step: Int) {
        show(pages[min(max(index + step, 0), pages.count - 1)], forward: step > 0)
    }

    /// Continue or Done. Moving on from the welcome page without Allow still asks for the folder, over
    /// the next page and with the reason still fresh, rather than later over nothing. It asks once
    /// that page has slid in, since the answer changes the pages.
    func next() {
        let asks = page == .welcome && seen.protectedArea != nil && seen.folder == .ask
        if isLast { done() } else { go(by: 1) }
        guard asks else { return }
        whenStill { [weak self] in
            guard let self, self.seen.folder == .ask else { return }
            self.askFolder()
        }
    }

    /// Whether this page has nothing left to allow, so Continue or Done is the next thing to press
    /// and carries the window's one default button. Until then the Allow… still to press carries it.
    var pageIsDone: Bool {
        let settings = Settings.shared.data
        switch page {
        case .welcome: return seen.protectedArea == nil || seen.folder == .granted
        case .shortcut: return (!settings.usesDoubleTap || seen.trusted) && seen.folder == .granted && seen.saveTarget == "file"
        case .liveInk: return true
        case .liveInkSetup: return seen.trusted && seen.screenRecordingSetUp && !callbacks.responders.codexSignInLeft
        case .agents: return true
        }
    }

    /// The banter's "Bye." belongs to one stay on the shortcut page.
    func leftShortcut() {
        var next = banter
        next.leftPage()
        if next != banter { banter = next }
    }

    /// The page changes a turn later, so a second Continue in one turn names the same page again.
    private func show(_ target: Page, forward: Bool) {
        guard target != page else { return }
        self.forward = forward
        stillAt = CACurrentMediaTime() + SetupView.settles(SetupView.slideDuration)
        dropFocus()
        // Back while the page is still sliding out, before that has reset it.
        if target == .shortcut { leftShortcut() }
        inkPlayer.isUp = target == .liveInk
        DispatchQueue.main.async {
            self.page = target
            if target == .agents { self.sawAgents = true }
            self.reached(target)
            self.turned()
        }
    }
}

/// One of setup's pages, laid out from the top of the room above the buttons.
@MainActor
struct SetupPage: View {
    let shows: SetupModel.Page
    @ObservedObject var model: SetupModel
    @ObservedObject private var settings = Settings.shared

    init(shows: SetupModel.Page, model: SetupModel) {
        self.shows = shows
        self.model = model
    }

    var body: some View {
        page(shows).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    @ViewBuilder private func page(_ page: SetupModel.Page) -> some View {
        switch page {
        case .welcome: welcome
        case .shortcut: shortcut
        case .liveInk: LiveInkPage(player: model.inkPlayer, responders: model.callbacks.responders)
        case .liveInkSetup:
            LiveInkSetupPage(guide: model.inkGuide, trusted: model.seen.trusted, screenRecording: model.seen.screenRecording,
                             pickerQuestion: model.seen.pickerQuestion,
                             callbacks: model.callbacks, responders: model.callbacks.responders)
        case .agents: agents
        }
    }

    // MARK: Pages

    private var welcome: some View {
        VStack(spacing: 14) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 96, height: 96)
                .padding(.top, 44)
                .accessibilityHidden(true)
            heading("Welcome to \(Identity.name)",
                    "Take screenshots with ⌘⇧3, 4 or 5, as before. Vignette keeps the recent ones one shortcut away, ready to draw on.")
            form {
                if let area = model.seen.protectedArea {
                    Section { folderRow(area) }
                }
                Section { Toggle("Open at login", isOn: $model.launchAtLogin) }
            }
        }
    }

    /// A permission, not a choice of folder: the folder is macOS's, and the row is here only
    /// because macOS protects it. So it says why Vignette needs it.
    @ViewBuilder private func folderRow(_ area: String) -> some View {
        let reason = "macOS saves your screenshots there."
        switch model.seen.folder {
        case .ask, .waiting:
            PermissionRow(symbol: "folder", title: "Vignette needs access to \(area)", reason: reason, status: .ask,
                          isDefault: true, busy: model.seen.folder == .waiting) { model.askFolder() }
        case .refused:
            PermissionRow(symbol: "folder", title: "Vignette doesn't have access to \(area)", reason: reason,
                          status: .refused, isDefault: true, allow: model.callbacks.openFolderSettings)
        case .granted:
            PermissionRow(symbol: "folder", title: "Vignette has access to \(area)", status: .granted) {}
        }
    }

    private var shortcut: some View {
        let spec = HotKeySpec.parse(settings.data.recentHotkey)
        return VStack(spacing: 14) {
            KeyPicture(spec: spec, fires: model.fires, motion: settings.motionScale).padding(.top, 60).padding(.bottom, 6)
            heading(shortcutHeading(spec), ShortcutSetting.caption(doubleTap: settings.data.usesDoubleTap))
            form {
                Section {
                    ShortcutSetting()
                    status(spec)
                }
            }
        }
        .whileShown {} stop: { model.leftShortcut() }
    }

    private func shortcutHeading(_ spec: HotKeySpec?) -> String {
        spec?.instruction ?? "Press \(settings.data.recentHotkey)"
    }

    /// One row that changes in place, rather than rows that come and go: the user is watching this
    /// spot for the answer. Only the symbol takes a colour, so the line never reads as a link.
    @ViewBuilder private func status(_ spec: HotKeySpec?) -> some View {
        if settings.data.usesDoubleTap, !model.seen.trusted {
            // A step to take, not a fault: nothing has gone wrong on a fresh install.
            PermissionRow(symbol: "lock.fill", title: "Needs Accessibility permission",
                          reason: SettingsView.accessibilityReason, status: .ask, isDefault: true) { model.callbacks.askAccessibility() }
        } else if model.seen.folder != .granted {
            // Nothing can appear until Vignette can read the folder, so that comes before trying the keys.
            folderRow(model.seen.protectedArea ?? "your screenshots folder")
        } else if model.seen.saveTarget != "file" {
            // A capture made now would never reach the folder, so the try below would fail.
            CaptureTargetRow(target: model.seen.saveTarget, isDefault: true, saveToFolder: model.callbacks.saveToFolder)
        } else if !model.seen.hasScreenshots {
            // Ahead of `fired`: with nothing in the folder the shortcut opens nothing, so saying
            // it worked would be saying so about an empty corner.
            line("Take a screenshot with ⌘⇧4 first.", symbol: "camera", tint: .accentColor)
        } else if let said = model.banter.line {
            SetupBanterLine(line: said, bounce: settings.motionScale > 0 ? model.banter.bounce : 0)
        } else if model.fires > 0 {
            // The stack has just come up beside this window, so the line points at it, then asks for
            // the hold, the half of the shortcut the caption describes and people miss.
            let hold = spec?.doubleTapKey != nil ? "holding the second tap" : "holding \(spec?.glyphs ?? settings.data.recentHotkey)"
            line("There they are. Now try \(hold).", symbol: "checkmark.circle.fill", tint: .installed, bounce: model.fires)
        } else if let key = spec?.doubleTapKey {
            line("Try it now: tap \(key.label) twice.", symbol: "hand.tap", tint: .accentColor)
        } else {
            line("Try it now: press \(spec?.glyphs ?? settings.data.recentHotkey).", symbol: "hand.tap", tint: .accentColor)
        }
    }

    // MARK: Pieces

    func heading(_ title: String, _ text: String) -> some View {
        VStack(spacing: 6) {
            Text(title).font(.title).bold()
            Text(text).multilineTextAlignment(.center).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true).frame(maxWidth: 400)
        }
    }

    func form<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        Form { content() }.formStyle(.grouped).scrollDisabled(true).fixedSize(horizontal: false, vertical: true)
    }

    private func line(_ text: String, symbol: String, tint: Color, bounce: Int = 0) -> some View {
        Label { Text(text).fixedSize(horizontal: false, vertical: true) } icon: {
            Image(systemName: symbol).foregroundStyle(tint)
                .symbolEffect(.bounce, value: settings.motionScale > 0 ? bounce : 0)
        }
    }
}
