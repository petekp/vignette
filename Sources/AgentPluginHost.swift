import Foundation

/// One agent's command line tool, as the installer runs it. Each step is one call, so a failure
/// names the step and the tool's own words.
struct PluginHost {
    let client: AgentClient
    /// The agent's config folder.
    let root: URL
    /// The tool's `HOME`: the home folder of the `AgentPlugins` that runs it.
    let home: URL
    var binary: () -> String?
    var run: (String, [String], TimeInterval, [String: String]) -> (status: Int32, output: String, timedOut: Bool)? = {
        Subprocess.run($0, $1, timeout: $2, environment: $3)
    }
    var id = AgentPlugin.id
    var marketplace = AgentPlugin.marketplace
    var antigravityName = AgentPlugin.antigravityName

    static let timeout: TimeInterval = 60

    init(client: AgentClient, root: URL, home: URL, binary: (() -> String?)? = nil) {
        self.client = client
        self.root = root
        self.home = home
        self.binary = binary ?? { PluginHost.binary(for: client, environment: AgentPlugin.appEnvironment) }
    }

    /// Where Claude Code's installer puts its tool. `AgentTools` looks past these.
    static let claudePaths = [
        "\(NSHomeDirectory())/.local/bin/claude", "\(NSHomeDirectory())/.claude/local/claude",
        "/opt/homebrew/bin/claude", "/usr/local/bin/claude",
    ]

    /// Where Antigravity's installer puts `agy`, its command line tool.
    static let agyPaths = ["\(NSHomeDirectory())/.local/bin/agy", "/opt/homebrew/bin/agy", "/usr/local/bin/agy"]

    /// The command that installs the plugin, as a person types it.
    static func tool(for client: AgentClient) -> String {
        switch client {
        case .claude: "claude"
        case .codex: "codex"
        case .antigravity: "agy"
        }
    }

    /// In a test launch, `claude`, `codex` and `agy` are only what `VIGNETTE_CLAUDE`, `VIGNETTE_CODEX`
    /// and `VIGNETTE_AGY` name (`AgentTools.forSessions`).
    static func binary(for client: AgentClient, environment: [String: String],
                       exists: (String) -> Bool = { FileManager.default.isExecutableFile(atPath: $0) }) -> String? {
        switch client {
        case .claude:
            return AgentTools.forSessions("VIGNETTE_CLAUDE", environment: environment, exists: exists) {
                AgentTools.path("claude", fixed: claudePaths, exists: exists)
            }
        case .codex:
            return AgentTools.forSessions("VIGNETTE_CODEX", environment: environment, exists: exists) {
                CodexConnection.binary(exists: exists)
            }
        case .antigravity:
            return AgentTools.forSessions("VIGNETTE_AGY", environment: environment, exists: exists) {
                AgentTools.path("agy", fixed: agyPaths, exists: exists)
            }
        }
    }

    /// `HOME` is `home`, which `CFFIXED_USER_HOME` moves for a test copy; the tool would read the
    /// real one from the environment. The config folder is passed only when it is not the default
    /// in that home: `CLAUDE_CONFIG_DIR` also moves Claude Code's `.claude.json` into it. agy has no
    /// such variable and installs into `$HOME/.gemini/config`, so its `HOME` is the folder that holds
    /// the root's `.gemini`.
    var environment: [String: String] {
        let defaultRoot = AgentPlugin.root(of: client, home: home, environment: [:])
        guard root.standardizedFileURL.path != defaultRoot.standardizedFileURL.path else { return ["HOME": home.path] }
        switch client {
        case .claude: return ["HOME": home.path, "CLAUDE_CONFIG_DIR": root.path]
        case .codex: return ["HOME": home.path, "CODEX_HOME": root.path]
        case .antigravity: return ["HOME": root.deletingLastPathComponent().deletingLastPathComponent().path]
        }
    }

    func installArguments(marketplaceFolder: URL) -> [[String]] {
        switch client {
        case .claude: return [["plugin", "marketplace", "add", marketplaceFolder.path], ["plugin", "install", id, "--scope", "user"]]
        case .codex: return [["plugin", "marketplace", "add", marketplaceFolder.path], ["plugin", "add", id]]
        case .antigravity: return [["plugin", "install", AgentPlugin.antigravityFolder(in: marketplaceFolder, name: antigravityName).path]]
        }
    }

    /// Claude Code reads a folder marketplace in place, so an update only records the new version.
    /// Codex copies the plugin into its cache, and adding it again copies the new one. Antigravity
    /// copies it into its `plugins` folder, and installing it again replaces that copy.
    func updateArguments(marketplaceFolder: URL) -> [[String]] {
        switch client {
        case .claude: return [["plugin", "update", id]]
        case .codex: return [["plugin", "add", id]]
        case .antigravity: return installArguments(marketplaceFolder: marketplaceFolder)
        }
    }

    var removeArguments: [[String]] {
        switch client {
        case .claude: return [["plugin", "uninstall", id, "--scope", "user"], ["plugin", "marketplace", "remove", marketplace]]
        case .codex: return [["plugin", "remove", id], ["plugin", "marketplace", "remove", marketplace]]
        case .antigravity: return [["plugin", "uninstall", antigravityName]]
        }
    }

    func install(from marketplaceFolder: URL) -> AgentPlugin.Result {
        steps(installArguments(marketplaceFolder: marketplaceFolder), done: .installed)
    }

    func update(from marketplaceFolder: URL) -> AgentPlugin.Result {
        steps(updateArguments(marketplaceFolder: marketplaceFolder), done: .updated)
    }

    /// A second uninstall fails in Claude Code with "not found in installed plugins", which is the
    /// state asked for, so it counts as done. So does a marketplace already gone.
    func remove() -> AgentPlugin.Result {
        steps(removeArguments, done: .removed) { output in
            let lower = output.lowercased()
            return lower.contains("not found") || lower.contains("not installed") || lower.contains("no marketplace")
        }
    }

    /// The installed version, from the tool's own list: Claude Code's `plugin list --json` is an
    /// array of `{id, version}`, Codex's an `installed` array of `{pluginId, version}`, and
    /// Antigravity's an array of `{name, version}` (agy 1.5.18).
    func installedVersion() -> String? {
        guard let tool = binary(), let listed = run(tool, ["plugin", "list", "--json"], Self.timeout, environment),
              listed.status == 0 else { return nil }
        return Self.version(of: client == .antigravity ? antigravityName : id, inList: Data(listed.output.utf8), client: client)
    }

    static func version(of id: String, inList data: Data, client: AgentClient) -> String? {
        let text = String(decoding: data, as: UTF8.self)
        // A tool may print a notice before the JSON.
        guard let start = text.firstIndex(where: { $0 == "[" || $0 == "{" }),
              let object = try? JSONSerialization.jsonObject(with: Data(text[start...].utf8)) else { return nil }
        switch client {
        case .claude:
            return (object as? [[String: Any]])?.first { $0["id"] as? String == id }?["version"] as? String
        case .codex:
            let installed = (object as? [String: Any])?["installed"] as? [[String: Any]]
            return installed?.first { $0["pluginId"] as? String == id }?["version"] as? String
        case .antigravity:
            return (object as? [[String: Any]])?.first { $0["name"] as? String == id }?["version"] as? String
        }
    }

    private func steps(_ commands: [[String]], done: AgentPlugin.Outcome,
                       tolerated: (String) -> Bool = { _ in false }) -> AgentPlugin.Result {
        guard let tool = binary() else {
            return AgentPlugin.Result(root: root, outcome: .noTool, detail: "no \(Self.tool(for: client)) at \(Self.paths(for: client).joined(separator: " ")) or on the login shell's PATH")
        }
        for arguments in commands {
            guard let result = run(tool, arguments, Self.timeout, environment) else {
                return AgentPlugin.Result(root: root, outcome: .failed, detail: "\(arguments.prefix(3).joined(separator: " ")) did not run")
            }
            if result.timedOut {
                return AgentPlugin.Result(root: root, outcome: .failed, detail: "\(arguments.prefix(3).joined(separator: " ")) did not answer in \(Int(Self.timeout)) s")
            }
            if result.status != 0 && !tolerated(result.output) {
                return AgentPlugin.Result(root: root, outcome: .failed,
                                          detail: "\(arguments.prefix(3).joined(separator: " ")): \(Subprocess.detail(result.output) ?? "exit \(result.status)")")
            }
        }
        return AgentPlugin.Result(root: root, outcome: done)
    }

    static func paths(for client: AgentClient) -> [String] {
        switch client {
        case .claude: AgentTools.searched("claude", fixed: claudePaths)
        case .codex: AgentTools.searched("codex", fixed: CodexConnection.binaryPaths)
        case .antigravity: AgentTools.searched("agy", fixed: agyPaths)
        }
    }
}
