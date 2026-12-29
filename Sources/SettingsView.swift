import AppKit
import Combine
import SwiftUI

@MainActor
struct SettingsView: View {
    static let width: CGFloat = 480
    /// Title bar plus a margin: how much of the screen's visible height a form may not use.
    static let screenRoom: CGFloat = 60
    /// The Agents footer, and the line under the setup page's heading.
    static let agentsLine = "Adds a plugin that lets you send drawings to your coding agents, and lets them show you images and reply with drawings."
    /// macOS's Accessibility alert gives no reason, so the row gives it, and the way around it.
    static let accessibilityReason = "Lets Vignette notice the double tap in any app. A key combination doesn't need it."

    let tab: SettingsTab
    let callbacks: SettingsWindowController.Callbacks
    let update: UpdateOffer

    @ObservedObject private var settings = Settings.shared
    private let accessibility = AccessibilityPermission.current
    /// What is on disk for each agent.
    @State private var agentRows = AgentPlugin.appStatuses()
    /// Why the last install or removal failed, by agent directory. The switch shows what the agent's
    /// settings say, so after a failure it is back where it was, and this says why.
    @State private var agentFailures: [URL: String] = [:]
    /// The switches whose install or removal is running, and where each is going.
    @State private var agentWorking: [URL: Bool] = [:]
    /// The agents installed while this window was up, whose open sessions don't have the plugin yet.
    @State private var agentsJustInstalled: Set<URL> = []
    /// Whether Claude Code's settings hold `ClaudeReadRule`, and why the last change to it failed.
    @State private var claudeReads = false
    @State private var claudeReadsFailure: String?
    @State private var grant = AccessibilityPermission.grant
    @State private var folderDenied = false
    /// Neither the Accessibility grant nor macOS's folder permission announces a change, so the
    /// rows that show them look again while the window is up.
    private let poll = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        Form {
            switch tab {
            case .general: general
            case .screenshots: screenshots
            case .liveInk: LiveInkSettings(callbacks: callbacks)
            case .agents: agents
            case .developer: developer
            }
        }
        .formStyle(.grouped)
        // A grouped form's scroll view bounces even when everything fits. This keeps it still
        // unless the form is taller than the window, which happens only under fit's screen cap.
        .scrollBounceBehavior(.basedOnSize)
        .animation(SettingsView.noticeMotion, value: settings.lastWriteFailed)
        .frame(width: SettingsView.width)
        .onAppear(perform: look)
        .onReceive(poll) { _ in look() }
    }

    private func look() {
        grant = AccessibilityPermission.grant
        folderDenied = callbacks.folderDenied()
    }

    /// How a notice in this window, such as a refused pair or live ink's offer, comes and goes.
    static var noticeMotion: Animation { Anim.spring(0.25 * Settings.shared.motionScale) }

    // MARK: General

    @ViewBuilder private var general: some View {
        // A section of its header alone draws no box round the masthead.
        Section { } header: { SettingsMasthead(offer: update) }
        SettingsWarnings()
        Section {
            ShortcutSetting()
            // Here the shortcut is not working yet, so it reads as a warning, where setup's lock
            // reads as a step still to take.
            if settings.data.usesDoubleTap, grant != .whole, !accessibility.isOptional {
                PermissionRow(symbol: "lock.fill", title: accessibility.needed,
                              reason: SettingsView.accessibilityReason, status: .refused) { Accessibility.request() }
            }
        } footer: {
            // Under the title, the wide pop-up would leave the caption half the row's width.
            footer(ShortcutSetting.caption(doubleTap: settings.data.usesDoubleTap))
        }
        Section("Recent screenshots") {
            LabeledContent("How many to show") {
                HStack(spacing: 4) {
                    TextField("", value: recentCount, format: .number)
                        .labelsHidden()
                        .textFieldStyle(.roundedBorder)
                        .multilineTextAlignment(.trailing)
                        .frame(width: 44)
                    Stepper("", value: recentCount, in: 1...100).labelsHidden()
                }
            }
            Toggle("Close after copying a drawing", isOn: binding(\.quickAnnotate))
        }
        Section {
            Toggle("Open at login", isOn: binding(\.launchAtLogin))
            Toggle(isOn: menuBarIcon) {
                Text("Show in menu bar")
                if settings.data.hideMenuBarIcon {
                    Text("Open Vignette again to get back to Settings.")
                }
            }
            if accessibility.isOptional { extrasRow }
        } header: {
            Text("System")
        } footer: {
            if accessibility.isOptional, grant == .none { footer(AccessibilityExtras.warning) }
        }
    }

    @ViewBuilder private var extrasRow: some View {
        switch grant {
        case .none:
            PermissionRow(symbol: "lock.fill", title: "Optional: \(accessibility.name)",
                          reason: AccessibilityExtras(shortcut: settings.data.recentHotkey, pair: settings.data.liveInkChordChoice,
                                                      agent: ResponderStatus.shared.namedAgent).summary,
                          status: .ask) { Accessibility.request() }
        case .someApps:
            PermissionRow(symbol: "lock.fill", title: "Optional: \(accessibility.name)", reason: AccessibilityExtras.onlySomeApps,
                          status: .refused, button: "Show Steps…") { Accessibility.request() }
        case .whole: EmptyView()
        }
    }

    // MARK: Screenshots

    @ViewBuilder private var screenshots: some View {
        Section {
            SaveToPicker()
            if settings.appleTarget != "file" { CaptureTargetRow(target: settings.appleTarget) { settings.saveCapturesAsFiles() } }
            if folderDenied {
                PermissionRow(symbol: "folder", title: "Vignette doesn't have access to this folder", status: .refused) {
                    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_FilesAndFolders")!)
                }
            }
            Picker("Format", selection: binding(\.format)) {
                Text("PNG").tag("png")
                Text("JPEG").tag("jpg")
            }
            Toggle("Shadow on window screenshots", isOn: binding(\.windowShadow))
        } footer: {
            footer("These change macOS's own screenshot settings.")
        }
        Section {
            Toggle("Copy to Clipboard", isOn: binding(\.copyOnCapture))
            Toggle(isOn: binding(\.annotateOnCapture)) {
                Text("Instant Draw")
                Text("Instead of showing a thumbnail.")
            }
            // Visible with "Instant Draw" on too: a thumbnail that comes back from the editor
            // without a copy, after Send for example, stays this long.
            LabeledContent("Show the thumbnail for") {
                HStack {
                    Slider(value: thumbnailSeconds, in: 2...15).labelsHidden().frame(width: 150)
                    Text("\(Int(settings.data.ui.thumbnailSeconds)) seconds").monospacedDigit()
                        .frame(width: 72, alignment: .trailing)
                }
            }
            if settings.data.appleThumbnail {
                LabeledContent {
                    Button("Turn Off") { settings.update { $0.appleThumbnail = false } }
                } label: {
                    Text("The macOS thumbnail is on")
                    Text("macOS holds each screenshot back while its thumbnail shows, so Vignette gets it about 5 seconds late.")
                }
            }
        } header: {
            Text("After a screenshot")
        } footer: {
            footer("While Vignette runs, its thumbnail replaces the macOS one. Quit Vignette and the macOS thumbnail comes back.")
        }
    }

    // MARK: Agents

    @ViewBuilder private var agents: some View {
        Section {
            if agentRows.isEmpty {
                Text("No Claude Code, Codex or Antigravity found on this Mac.")
            } else {
                ForEach(agentRows) { row in
                    Toggle(isOn: installed(row)) {
                        AgentName(row: row, failure: agentFailures[row.root],
                                  working: agentWorking[row.root], justInstalled: agentsJustInstalled.contains(row.root))
                    }
                    .disabled(agentWorking[row.root] != nil || !row.hasTool)
                }
            }
        } footer: {
            if !agentRows.isEmpty { footer(SettingsView.agentsLine) }
        }
        .onAppear {
            agentFailures = callbacks.agentFailures()
            refreshAgents()
        }
        .onReceive(NotificationCenter.default.publisher(for: AgentTools.found)) { _ in refreshAgents() }
        CaptureAppsSetting(isOn: binding(\.sendCaptureApps))
        if let claude = claudeRow, claude.installed {
            Section {
                Toggle(isOn: Binding(get: { claudeReads }, set: { on in
                    claudeReadsFailure = ClaudeReadRule.apply(on, in: claude.root)
                    refreshAgents()
                })) {
                    Text(ClaudeReadRule.title)
                    Text(claudeReadsFailure ?? ClaudeReadRule.explanation)
                }
            }
        }
    }

    /// On installs the plugin and off removes it. While the agent's tool runs the switch shows where
    /// it is going; after, it reads the agent's settings, so a failed install leaves it off.
    private func installed(_ row: AgentPluginStatus) -> Binding<Bool> {
        Binding(get: { agentWorking[row.root] ?? row.installed }, set: { on in
            agentWorking[row.root] = on
            agentFailures[row.root] = nil
            let finish = { (results: [AgentPlugin.Result]) in
                agentWorking[row.root] = nil
                let failed = results.first { [.failed, .noTool].contains($0.outcome) }
                agentFailures[row.root] = failed.map { "Couldn't \(on ? "install" : "remove"): \($0.detail)" }
                if on && failed == nil { agentsJustInstalled.insert(row.root) } else if !on { agentsJustInstalled.remove(row.root) }
                refreshAgents()
            }
            if on { callbacks.installAgentPlugin(row.root, finish) } else { callbacks.removeAgentPlugin(row.root) { finish([$0]) } }
        })
    }

    private func refreshAgents() {
        agentRows = AgentPlugin.appStatuses()
        claudeReads = claudeRow.map { ClaudeReadRule.isSet(in: $0.root) } ?? false
    }

    private var claudeRow: AgentPluginStatus? { agentRows.first { $0.client == .claude } }

    // MARK: Developer

    private var developer: some View {
        Section {
            HStack {
                Button("Tweak UI…") { callbacks.openTweaks() }
                Button("Open Log") { NSWorkspace.shared.open(Log.url) }
                Button("Reveal settings.json") { NSWorkspace.shared.activateFileViewerSelecting([Settings.fileURL]) }
            }
        } footer: {
            Text("This tab shows because debug is on in settings.json.").font(.caption).foregroundStyle(.secondary)
        }
    }

    // MARK: Bindings

    private func binding<T>(_ path: WritableKeyPath<SettingsData, T>) -> Binding<T> {
        Binding(get: { settings.data[keyPath: path] }, set: { v in settings.update { $0[keyPath: path] = v } })
    }

    private var recentCount: Binding<Int> {
        Binding(get: { settings.data.recentCount }, set: { n in settings.update { $0.recentCount = min(max(n, 1), 100) } })
    }

    /// Whole seconds, rounded here rather than by the slider's `step`, which draws a tick for each.
    private var thumbnailSeconds: Binding<Double> {
        Binding(get: { settings.data.ui.thumbnailSeconds },
                set: { v in settings.update { $0.ui.thumbnailSeconds = v.rounded() } })
    }

    private var menuBarIcon: Binding<Bool> {
        Binding(get: { !settings.data.hideMenuBarIcon }, set: { on in settings.update { $0.hideMenuBarIcon = !on } })
    }

    private func footer(_ text: String) -> some View {
        Text(text).font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}
