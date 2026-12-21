import AppKit

/// Where an agent session runs, found and brought forward only when the person asks, as a live ink
/// note card's Show session button does while its session waits on them. Send never brings an app
/// forward (`docs/rules/send.md`); this is the person's own request.
enum SessionShowing {
    enum Place: Equatable, Sendable {
        /// A terminal in the Herdr app, by herdr-core's address, such as `t7`.
        case herdr(terminal: String)
        /// The app whose process runs the session or holds it: a terminal app, or the agent's own app.
        case app(pid: Int32)

        var forLog: String {
            switch self {
            case .herdr(let terminal): return "herdr=\(terminal)"
            case .app(let pid): return "app=\(pid)"
            }
        }
    }

    /// How long Herdr may take to answer. Its reads answered in 5 to 20 ms (`HerdrFocus.readTimeout`).
    static let herdrTimeout: TimeInterval = 1

    /// Where `destination` runs. A Claude Code session runs in the process `claudeProcess`, the one
    /// whose plugin inbox holds it: the Herdr terminal running that process, else the nearest app
    /// among the process's parents, such as Ghostty or Terminal. A Codex thread or an Antigravity
    /// conversation is in its agent's app, when that app runs. Nil when none is found. It blocks, so
    /// it never runs on the main thread.
    static func place(of destination: AgentDestination, claudeProcess: Int32?) -> Place? {
        switch destination.address {
        case .claudeSession:
            guard let pid = claudeProcess else { return nil }
            if let terminal = herdrTerminal(running: pid) { return .herdr(terminal: terminal) }
            return appAncestor(of: pid).map { .app(pid: $0) }
        case .codexThread:
            return runningApp(AgentApp.codexBundleID).map { .app(pid: $0) }
        case .antigravityConversation:
            return runningApp(AntigravityServer.bundleID).map { .app(pid: $0) }
        }
    }

    /// Shows the place inside its app, as Herdr shows its terminal, and answers the app's process
    /// for `bringForward`, or nil when it could not. It may block on Herdr, so it never runs on the
    /// main thread.
    static func showInside(_ place: Place) -> Int32? {
        switch place {
        case .herdr(let terminal):
            guard let app = HerdrFocus.appToRun(),
                  let answer = Subprocess.run(app, ["do", "agent.focus", "--terminal", terminal], timeout: herdrTimeout, includingErrors: true),
                  answer.status == 0, !answer.timedOut else {
                Log.write("[live-ink] Herdr didn't show terminal \(terminal)")
                return nil
            }
            return runningApp(HerdrFocus.bundleID)
        case .app(let pid):
            return pid
        }
    }

    /// Brings the app `pid` forward. Answers whether macOS took it.
    @MainActor
    static func bringForward(_ pid: Int32) -> Bool {
        NSRunningApplication(processIdentifier: pid)?.activate() ?? false
    }

    /// The Herdr terminal whose foreground process is `pid`, as `HerdrFocus` matches a terminal to a
    /// Claude Code inbox.
    private static func herdrTerminal(running pid: Int32) -> String? {
        guard HerdrFocus.appToRun() != nil, let core = HerdrFocus.coreToRun() else { return nil }
        let lines = AppServer.converse(core, ["connect"], [HerdrFocus.terminalListRequest], timeout: herdrTimeout)
        return HerdrFocus.terminalRecords(in: lines)?.first { $0.value.pid == pid }?.key
    }

    /// The nearest of `pid`'s parents, `pid` itself first, that is an app with a Dock icon.
    static func appAncestor(of pid: Int32, parent: (Int32) -> Int32? = parentProcess(of:),
                            isApp: (Int32) -> Bool = { NSRunningApplication(processIdentifier: $0)?.activationPolicy == .regular }) -> Int32? {
        var current: Int32? = pid
        var seen: Set<Int32> = []
        while let process = current, process > 1, seen.insert(process).inserted {
            if isApp(process) { return process }
            current = parent(process)
        }
        return nil
    }

    static func parentProcess(of pid: Int32) -> Int32? {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var name: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        guard sysctl(&name, 4, &info, &size, nil, 0) == 0, size > 0 else { return nil }
        return info.kp_eproc.e_ppid
    }

    private static func runningApp(_ bundleID: String) -> Int32? {
        NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first?.processIdentifier
    }
}
