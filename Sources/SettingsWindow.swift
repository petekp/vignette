import AppKit
import Combine
import SwiftUI

/// A thin editor over settings.json.
@MainActor
final class SettingsWindowController: NSObject, NSWindowDelegate, NSToolbarDelegate {
    /// What the window asks AppDelegate for rather than doing itself.
    struct Callbacks {
        var openTweaks: () -> Void = {}
        /// Both answer on the main thread once the agent's tool has, which takes a second or more.
        var installAgentPlugin: (URL, @escaping ([AgentPlugin.Result]) -> Void) -> Void = { _, done in done([]) }
        var removeAgentPlugin: (URL, @escaping (AgentPlugin.Result) -> Void) -> Void = { root, done in
            done(AgentPlugin.Result(root: root, outcome: .absent))
        }
        var folderDenied: () -> Bool = { false }
        /// Why the last install failed, by agent directory, whatever started it.
        var agentFailures: () -> [URL: String] = { [:] }
        /// Whether the one-time live ink offer is open, and its answer: on turns live ink on.
        var liveInkOffered: () -> Bool = { false }
        var answerLiveInkOffer: (Bool) -> Void = { _ in }
    }

    var callbacks = Callbacks()
    let update = UpdateOffer()

    private let settings = Settings.shared
    private var window: NSWindow?
    private var hosting: NSHostingView<SettingsView>?
    private var tab: SettingsTab = .general
    private var watch: AnyCancellable?
    private var notSavedWatch: AnyCancellable?

    /// `tab` is the tab to open on, for a window opened to ask something; nil keeps the last one.
    /// `activating` is false for a window the user did not ask for: it comes up where they can see
    /// it without taking the keyboard from what they are doing.
    func show(tab: SettingsTab? = nil, activating: Bool = true) {
        let win = window ?? makeWindow()
        let wasVisible = win.isVisible
        select(tab ?? self.tab, animated: wasVisible)
        if !wasVisible { win.center() }
        if activating {
            win.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
        } else {
            win.orderFront(nil)
        }
        // AppKit gives a new window's first text field the keyboard, which outlines the count and
        // selects it; nothing here is waiting to be typed, and Tab still reaches the field.
        if !wasVisible { DispatchQueue.main.async { win.makeFirstResponder(nil) } }
    }

    private func makeWindow() -> NSWindow {
        let win = NSWindow(contentRect: NSRect(x: 0, y: 0, width: SettingsView.width, height: 200),
                           styleMask: [.titled, .closable], backing: .buffered, defer: false)
        win.isReleasedWhenClosed = false
        win.delegate = self
        win.toolbarStyle = .preference
        let toolbar = NSToolbar(identifier: "settings")
        toolbar.delegate = self
        toolbar.allowsUserCustomization = false
        toolbar.displayMode = .iconAndLabel
        win.toolbar = toolbar
        window = win
        watch = settings.$data.sink { [weak self] data in
            guard let self else { return }
            self.debugChanged(data.debug)
            // The form is laid out after this notification, so the window follows a turn later.
            DispatchQueue.main.async { self.fit(animated: true) }
        }
        // A failed write comes after the change that `data` published, so its warning refits too.
        notSavedWatch = settings.$lastWriteFailed.removeDuplicates().dropFirst().sink { [weak self] _ in
            DispatchQueue.main.async { self?.fit(animated: true) }
        }
        return win
    }

    /// The Developer tab exists only while `debug` is on, and the file can turn it off under a
    /// window that is showing that tab.
    private func debugChanged(_ debug: Bool) {
        guard let toolbar = window?.toolbar else { return }
        let identifier = SettingsTab.developer.itemIdentifier
        let index = toolbar.items.firstIndex { $0.itemIdentifier == identifier }
        if debug, index == nil {
            toolbar.insertItem(withItemIdentifier: identifier, at: toolbar.items.count)
        } else if !debug, let index {
            toolbar.removeItem(at: index)
            if tab == .developer {
                if window?.isVisible == true { select(.general, animated: true) } else { tab = .general }
            }
        }
    }

    private func select(_ tab: SettingsTab, animated: Bool) {
        guard let win = window else { return }
        self.tab = tab
        win.title = tab.name
        win.toolbar?.selectedItemIdentifier = tab.itemIdentifier
        let view = NSHostingView(rootView: SettingsView(tab: tab, callbacks: callbacks, update: update))
        hosting = view
        win.contentView = view
        fit(animated: animated)
    }

    /// The window is the height of the form it holds. That height changes with the tab and with
    /// the form's own contents: the recorder comes and goes with the kind of shortcut, and a
    /// caption with the menu bar icon.
    private func fit(animated: Bool) {
        guard let win = window, let hosting else { return }
        // A newly set form measures 2 pt short after its first layout pass and settles on the
        // second, so a window fitted after one pass left General and Screenshots scrolling by 2 pt.
        hosting.layoutSubtreeIfNeeded()
        hosting.needsLayout = true
        hosting.layoutSubtreeIfNeeded()
        // The window has no resize control, so a form taller than the screen would hang off the
        // bottom where nothing can reach it. Capped, the form scrolls inside the window instead.
        let screen = (win.screen ?? NSScreen.main)?.visibleFrame.height ?? .greatestFiniteMagnitude
        let height = min(hosting.fittingSize.height, screen - SettingsView.screenRoom)
        let frame = win.frameRect(forContentRect: NSRect(x: 0, y: 0, width: SettingsView.width, height: height))
        guard abs(frame.height - win.frame.height) > 0.5 else { return }
        // The top-left corner stays put: the title bar is what the eye is anchored on while the
        // window grows or shrinks.
        var target = win.frame
        target.origin.y = win.frame.maxY - frame.height
        target.size = frame.size
        win.setFrame(target, display: true, animate: animated)
    }

    private var tabs: [SettingsTab] {
        SettingsTab.allCases.filter { $0 != .developer || settings.data.debug }
    }

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        tabs.map(\.itemIdentifier)
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        SettingsTab.allCases.map(\.itemIdentifier)
    }

    func toolbarSelectableItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        SettingsTab.allCases.map(\.itemIdentifier)
    }

    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier identifier: NSToolbarItem.Identifier,
                 willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
        guard let tab = SettingsTab(itemIdentifier: identifier) else { return nil }
        let item = NSToolbarItem(itemIdentifier: identifier)
        item.label = tab.name
        item.image = NSImage(systemSymbolName: tab.symbol, accessibilityDescription: tab.name)
        item.target = self
        item.action = #selector(pickTab(_:))
        return item
    }

    @objc private func pickTab(_ sender: NSToolbarItem) {
        guard let tab = SettingsTab(itemIdentifier: sender.itemIdentifier) else { return }
        select(tab, animated: true)
    }

    /// A closed window keeps no form, so the form's poll ends with it. `show` makes a new one.
    func windowWillClose(_ notification: Notification) {
        DispatchQueue.main.async { [self] in
            if window?.isVisible == false {
                window?.contentView = nil
                hosting = nil
            }
            FocusReturn.shared.restore(reason: "settings closed")
        }
    }
}

/// The one Accessibility pane, and the one place that opens it.
enum Accessibility {
    static func openSystemSettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }

    /// Asks for trust the way macOS offers it: its own alert, which lists the app in the pane and
    /// whose button opens it. Where the permission is optional macOS lists the app and shows no alert,
    /// so the pane opens at once. Elsewhere it is opened here only when that alert has not come up by
    /// `alertWait`. Opening both at once put the pane in front of the alert, which then waited
    /// behind it and outlived the grant.
    ///
    /// While the alert is up, a request brings it to the front instead of asking again, since any
    /// window can cover it. Asking again would queue a second alert, which comes up after the first
    /// is answered.
    ///
    /// Deny on the alert, or quitting System Settings without the grant, hands the focus to the app
    /// the user had before Vignette. That app covers the window that asked, and Vignette has no Dock
    /// icon to bring it back by, so the window comes back then. A grant is left to the windows,
    /// which poll for it.
    @MainActor
    static func request() {
        if let alert = alertOwnerPID {
            bringForward(alert)
            return
        }
        let asking = NSApp.keyWindow
        let raisesAlert = !AccessibilityPermission.current.isOptional
        _ = ModifierTap.trusted(prompt: true)
        Task { @MainActor in
            let opened: Bool
            if raisesAlert, await holds(within: alertWait, { alertIsUp }) {
                while alertIsUp { try? await Task.sleep(for: .milliseconds(100)) }
                opened = false
            } else {
                openSystemSettings()
                opened = true
            }
            // Measured: the alert's Open System Settings puts System Settings in front by the time
            // the alert is gone, and its Deny leaves the app from before in front.
            if await holds(within: opened ? .seconds(3) : .milliseconds(300), { systemSettingsInFront }),
               let settings = NSWorkspace.shared.frontmostApplication {
                AccessibilityGuide.shared.start(beside: settings)
                while !settings.isTerminated, AccessibilityPermission.grant != .whole {
                    try? await Task.sleep(for: .milliseconds(250))
                }
            }
            guard AccessibilityPermission.grant != .whole, let asking, asking.isVisible else { return }
            Log.write("[accessibility] not granted; \"\(asking.title)\" comes back to the front")
            asking.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    /// Measured: the alert was up within half a second of the request.
    private static let alertWait: Duration = .milliseconds(1500)

    private static var systemSettingsInFront: Bool {
        NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "com.apple.systempreferences"
    }

    @MainActor
    private static func holds(within limit: Duration, _ condition: () -> Bool) async -> Bool {
        let deadline = ContinuousClock.now + limit
        while !condition() {
            guard ContinuousClock.now < deadline else { return false }
            try? await Task.sleep(for: .milliseconds(100))
        }
        return true
    }

    /// The alert belongs to macOS's `universalAccessAuthWarn` process. Window owner names and pids
    /// need no Screen Recording permission. If Apple renames the process, this reads nil and the pane
    /// opens as well.
    private static var alertOwnerPID: pid_t? {
        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
        let alert = windows.first { $0[kCGWindowOwnerName as String] as? String == "universalAccessAuthWarn" }
        return alert?[kCGWindowOwnerPID as String] as? pid_t
    }

    private static var alertIsUp: Bool { alertOwnerPID != nil }

    @MainActor
    private static func bringForward(_ pid: pid_t) {
        guard let alert = NSRunningApplication(processIdentifier: pid) else { return }
        NSApp.yieldActivation(to: alert)
        let raised = alert.activate()
        Log.write("[accessibility] macOS's alert is already up; \(raised ? "brought it to the front" : "could not bring it to the front")")
    }
}

extension Color {
    /// System green is too light to read as text on a light row (2:1 against white), so light mode
    /// takes Apple's increased-contrast green, 4.4:1. Dark mode keeps system green.
    static let installed = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            ? .systemGreen
            : NSColor(srgbRed: 36 / 255, green: 138 / 255, blue: 61 / 255, alpha: 1)
    })
}
