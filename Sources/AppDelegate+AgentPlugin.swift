import AppKit

/// Vignette's plugin for the agents on this Mac: put in, taken out, and offered in setup.
extension AppDelegate {
    /// Launch: the offer if it has never been made, then the marketplace written and every
    /// installed plugin brought up to this app's version (`AgentPlugins.launch`).
    /// Answers whether the offer was made.
    func startAgentPlugin() -> Bool {
        let offered = settings.data.agentSkillChoice == .unasked && offerAgentPlugin()
        agentPlugins.launch { _ in }
        return offered
    }

    /// The Agents tab's switch, the setup window and `install-skill`. `AgentPlugins` logs each
    /// result, and the Agents tab shows a failure under the agent's name.
    func installAgentPlugin(into roots: [URL], completion: @escaping ([AgentPlugin.Result]) -> Void = { _ in }) {
        agentPlugins.install(into: roots) { [weak self] results in
            for result in results {
                let failed = [.failed, .noTool].contains(result.outcome)
                self?.pluginFailures[result.root] = failed ? "Couldn't install: \(result.detail)" : nil
            }
            completion(results)
        }
    }

    /// A person turning agents on, in setup or the Agents tab: the plugin, and for Claude Code the
    /// permission to open the drawings Vignette sends (`ClaudeReadRule`), once the plugin is in.
    /// `install-skill` installs without it, since a script must not change a person's settings.
    func turnOnAgents(_ roots: [URL], completion: @escaping ([AgentPlugin.Result]) -> Void = { _ in }) {
        installAgentPlugin(into: roots) { results in
            for result in results where ![.failed, .noTool].contains(result.outcome) && AgentPlugin.appClient(of: result.root) == .claude {
                ClaudeReadRule.apply(true, in: result.root)
            }
            completion(results)
        }
    }

    /// Setup has closed by the time its install answers, so a failure opens the Agents tab, which
    /// says why and whose switch tries again.
    func installAgentPluginFromSetup(_ roots: [URL]) {
        turnOnAgents(roots) { [weak self] results in
            guard results.contains(where: { [.failed, .noTool].contains($0.outcome) }) else { return }
            self?.settingsWindow.show(tab: .agents, activating: false)
        }
    }

    /// The Agents tab's switch, turned off. For Claude Code the permission goes with the plugin, so
    /// its settings are left as they were before Vignette.
    func removeAgentPlugin(from root: URL, completion: @escaping (AgentPlugin.Result) -> Void) {
        agentPlugins.remove(from: root) { result in
            if ![.failed, .noTool].contains(result.outcome), AgentPlugin.appClient(of: root) == .claude {
                ClaudeReadRule.apply(false, in: root)
            }
            completion(result)
        }
    }

    /// The offer, once: the app has never asked and this Mac has an agent directory. The offer is
    /// the Settings window, and the answer is the switches in it.
    /// Recorded as `off` as it is made, so the question is asked once whatever the user does.
    func offerAgentPlugin() -> Bool {
        let roots = AgentPlugin.appRoots()
        guard !roots.isEmpty else { return false }
        settings.update { $0.agentSkill = AgentSkill.off.rawValue }
        Log.write("[plugin] offered \(roots.map(\.lastPathComponent).joined(separator: " "))")
        settingsWindow.show(tab: .agents, activating: false)
        return true
    }

    func installedPluginRoots() -> [String] {
        AgentPlugin.appStatuses().filter(\.installed).map(\.root.path)
    }

    /// `vignette://install-skill`, for a script: it installs the plugin for every agent on this Mac,
    /// or with `root=` into that one config folder, and answers when the agents' tools have. It
    /// writes no setting; the agents' own settings are what a later launch reads.
    func installSkill(_ request: CommandRequest) {
        if let root = request.root, !settings.data.debug {
            Commands.error("install-skill", .debugDisabled, "root=\(root.path) needs \"debug\": true in settings.json"); return
        }
        guard AgentPlugin.bundled != nil, AgentPlugin.bundledSkill != nil else {
            Commands.error("install-skill", .missingFile, "the plugin is not in the bundle"); return
        }
        let roots = request.root.map { [$0] } ?? AgentPlugin.appRoots()
        guard !roots.isEmpty else {
            Commands.error("install-skill", .noAgent, "no agent folder in this home folder"); return
        }
        installAgentPlugin(into: roots) { results in
            let detail = results.filter { ![.absent].contains($0.outcome) }
                .map { "\($0.root.path)=\($0.outcome.rawValue)" }.joined(separator: " ")
            if let bad = results.first(where: { [.failed, .noTool].contains($0.outcome) }) {
                Commands.error("install-skill", bad.outcome == .noTool ? .noAgent : .writeFailed,
                               bad.detail.isEmpty ? detail : "\(detail) \(bad.detail)")
                return
            }
            Commands.ok("install-skill", detail)
        }
    }
}
