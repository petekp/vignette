import Foundation

/// The plugin Vignette installs into Claude Code, Codex and Antigravity. It carries the agent skill,
/// and for Claude Code the monitor and hooks that deliver a drawing sent from Vignette into a running
/// session (`ClaudeCodeConnection`, docs/claude-code-without-herdr-2026-09-27.md). Antigravity gets
/// a plugin of its own that carries the skill alone (`antigravityFolder(in:)`).
///
/// Each agent installs it with its own command line tool, from a marketplace the app writes into its
/// Application Support folder: the bundled `agent-plugin` folder, the bundled skill, and the path of
/// this app's session inboxes, which the scripts read. A fork writes its own marketplace, named by its
/// URL scheme, with its own inboxes. Claude Code's sessions read the rewritten folder at their next
/// start or `/reload-plugins`.
enum AgentPlugin {
    static let name = "vignette"
    static var marketplace: String { Identity.urlScheme }
    /// The plugin's id in Claude Code's and Codex's commands and settings.
    static var id: String { "\(name)@\(marketplace)" }
    /// The plugin's name in Antigravity, which names a plugin by its folder and has no marketplace: the
    /// URL scheme, so a fork's plugin is its own.
    static var antigravityName: String { marketplace }

    /// The marketplace template in the bundle; nil in a bundle that does not carry it (the test bundle).
    static var bundled: URL? { Bundle.main.url(forResource: "agent-plugin", withExtension: nil) }
    /// The skill, bundled from `skills/vignette`, which stays there in the repo because people link to it.
    static var bundledSkill: URL? { Bundle.main.url(forResource: name, withExtension: nil) }
    /// Where the app writes the marketplace the agents install from.
    static let marketplaceFolder = Identity.applicationSupportURL.appendingPathComponent("agent-plugin")
    /// Where each running Claude Code session's inbox is, one folder per Claude Code process.
    static let inboxRoot = Identity.applicationSupportURL.appendingPathComponent("claude-sessions")

    /// The plugin's folder inside a marketplace.
    static func pluginFolder(in marketplace: URL) -> URL {
        marketplace.appendingPathComponent("plugins").appendingPathComponent(name)
    }

    /// Antigravity's plugin inside a marketplace: a manifest and the skill, nothing else. Antigravity
    /// would read the Claude Code plugin's hooks under the Agent Plugins spec, and they run Claude
    /// Code's inbox scripts. `agy plugin install` names the plugin by this folder.
    static func antigravityFolder(in marketplace: URL, name: String = antigravityName) -> URL {
        marketplace.appendingPathComponent("antigravity").appendingPathComponent(name)
    }

    /// The `version` in the plugin's Claude Code manifest, which the Codex manifest repeats.
    static func version(inMarketplace folder: URL) -> String? {
        let manifest = pluginFolder(in: folder).appendingPathComponent(".claude-plugin/plugin.json")
        guard let data = try? Data(contentsOf: manifest),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return object["version"] as? String
    }

    // MARK: The agents

    /// The agents' config folders on this Mac that exist, Claude Code's, Codex's then Antigravity's:
    /// `~/.claude`, `~/.codex` and `~/.gemini/config`, or where `CLAUDE_CONFIG_DIR` and `CODEX_HOME`
    /// point. A test launch never gets
    /// the person's own (`guarded`), so the launch, setup and the Agents tab cannot reach them.
    static func roots(home: URL, environment: [String: String], personHome: URL = AgentPlugin.personHome) -> [URL] {
        existingRoots(home: home, environment: environment).filter { !isGuarded($0, environment: environment, personHome: personHome) }
    }

    /// The folders `roots` leaves out: the person's own agent folders, in a test launch.
    static func guarded(home: URL, environment: [String: String], personHome: URL = AgentPlugin.personHome) -> [URL] {
        existingRoots(home: home, environment: environment).filter { isGuarded($0, environment: environment, personHome: personHome) }
    }

    /// The home folder in the user database. `CFFIXED_USER_HOME` moves `NSHomeDirectory` for a test
    /// launch but not this, so it always names the person's own folders.
    static let personHome: URL = {
        guard let entry = getpwuid(getuid()), let path = entry.pointee.pw_dir else { return FileManager.default.homeDirectoryForCurrentUser }
        return URL(fileURLWithPath: String(cString: path))
    }()

    private static func existingRoots(home: URL, environment: [String: String]) -> [URL] {
        AgentClient.allCases.map { root(of: $0, home: home, environment: environment) }.filter { url in
            var isDirectory: ObjCBool = false
            return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) && isDirectory.boolValue
        }
    }

    /// Whether `folder` is in one of the person's own agent folders and this is a test launch, which
    /// `VIGNETTE_SETTINGS` marks. A test copy that must install the plugin moves the home folder
    /// with `CFFIXED_USER_HOME`.
    static func isGuarded(_ folder: URL, environment: [String: String], personHome: URL) -> Bool {
        isPersons(folder, environment: environment, personHome: personHome)
    }

    static func root(of client: AgentClient, home: URL, environment: [String: String] = ProcessInfo.processInfo.environment) -> URL {
        switch client {
        case .claude: return environment["CLAUDE_CONFIG_DIR"].map { URL(fileURLWithPath: $0) } ?? home.appendingPathComponent(".claude")
        case .codex: return environment["CODEX_HOME"].map { URL(fileURLWithPath: $0) } ?? home.appendingPathComponent(".codex")
        case .antigravity: return home.appendingPathComponent(".gemini/config")
        }
    }

    /// Which agent a config folder belongs to: `.claude`, `.codex` and `.gemini/config` by name, and a
    /// folder `CLAUDE_CONFIG_DIR` or `CODEX_HOME` names by that.
    static func client(of root: URL, environment: [String: String]) -> AgentClient? {
        let path = root.standardizedFileURL.path
        if environment["CLAUDE_CONFIG_DIR"].map({ URL(fileURLWithPath: $0).standardizedFileURL.path }) == path { return .claude }
        if environment["CODEX_HOME"].map({ URL(fileURLWithPath: $0).standardizedFileURL.path }) == path { return .codex }
        switch root.lastPathComponent {
        case ".claude": return .claude
        case ".codex": return .codex
        case "config" where root.deletingLastPathComponent().lastPathComponent == ".gemini": return .antigravity
        default: return nil
        }
    }

    /// Whether the agent's own settings have the plugin enabled. These are the files the command line
    /// tools write, read here so a window can ask without running one: Claude Code's `enabledPlugins`
    /// in `settings.json`, Codex's `[plugins."<id>"]` table in `config.toml`, and for Antigravity the
    /// plugin's folder under `plugins`, unless `config.json`'s `plugins` map turned it off.
    static func isInstalled(in root: URL, client: AgentClient, id: String = AgentPlugin.id,
                            antigravityName: String = AgentPlugin.antigravityName) -> Bool {
        switch client {
        case .claude:
            guard let data = try? Data(contentsOf: root.appendingPathComponent("settings.json")),
                  let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let enabled = object["enabledPlugins"] as? [String: Any] else { return false }
            return enabled[id] as? Bool == true
        case .codex:
            guard let text = try? String(contentsOf: root.appendingPathComponent("config.toml"), encoding: .utf8) else { return false }
            return codexEnabled(id: id, config: text)
        case .antigravity:
            let manifest = root.appendingPathComponent("plugins/\(antigravityName)/plugin.json")
            guard FileManager.default.fileExists(atPath: manifest.path) else { return false }
            let config = (try? Data(contentsOf: root.appendingPathComponent("config.json")))
                .flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
            let entry = (config?["plugins"] as? [String: Any])?[antigravityName] as? [String: Any]
            return entry?["enabled"] as? Bool != false
        }
    }

    /// `enabled = true` in the `[plugins."<id>"]` table of a Codex `config.toml`.
    static func codexEnabled(id: String, config: String) -> Bool {
        var inTable = false
        for raw in config.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("[") {
                inTable = line == "[plugins.\"\(id)\"]"
                continue
            }
            guard inTable else { continue }
            let pair = line.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            if pair.count == 2, pair[0] == "enabled" { return pair[1] == "true" }
        }
        return false
    }

    static func status(of root: URL, client: AgentClient) -> AgentPluginStatus {
        AgentPluginStatus(root: root, client: client, installed: isInstalled(in: root, client: client),
                          hasTool: PluginHost.binary(for: client, environment: appEnvironment) != nil)
    }

    /// One row per agent on this Mac, in the order `roots` lists them.
    static func statuses(home: URL, environment: [String: String], personHome: URL) -> [AgentPluginStatus] {
        roots(home: home, environment: environment, personHome: personHome).compactMap { root in
            client(of: root, environment: environment).map { status(of: root, client: $0) }
        }
    }

    // MARK: Outcomes

    enum Outcome: String {
        case installed, updated, removed
        case absent                 // nothing to remove
        case kept                   // an old skill left where it was, because it is a link
        case noTool = "no-tool"     // the agent's command line tool is not on this Mac
        case failed
    }

    struct Result: Equatable, Sendable {
        let root: URL
        let outcome: Outcome
        var detail = ""
    }
}

/// One agent's line in the Agents tab and on setup's last page.
struct AgentPluginStatus: Equatable, Identifiable {
    let root: URL
    let client: AgentClient
    let installed: Bool
    /// Whether the agent's command line tool, which installs the plugin, is on this Mac.
    let hasTool: Bool

    var name: String { client.label }
    /// The name its logo has under `Resources/agents`.
    var logoKey: String { client.rawValue }
    var id: String { root.path }
}

/// Comparing two folders file by file, for the marketplace copy the app writes.
enum SkillFiles {
    /// True when `installed` holds exactly the files `source` does, byte for byte. .DS_Store is
    /// skipped on both sides: macOS leaves it behind. An unreadable file matches nothing, so the
    /// copy is written again.
    static func matches(source: URL, installed: URL) -> Bool {
        let wanted = files(under: source), found = files(under: installed)
        guard Set(wanted.keys) == Set(found.keys) else { return false }
        return wanted.allSatisfy { name, data in
            guard let data, let other = found[name] ?? nil else { return false }
            return data == other
        }
    }

    /// Every regular file under `folder`, keyed by its path inside it, the marketplace's lists in
    /// their dot folders included.
    static func files(under folder: URL) -> [String: Data?] {
        guard let walk = FileManager.default.enumerator(atPath: folder.path) else { return [:] }
        var out: [String: Data?] = [:]
        for case let path as String in walk where (path as NSString).lastPathComponent != ".DS_Store" {
            guard walk.fileAttributes?[.type] as? FileAttributeType == .typeRegular else { continue }
            out.updateValue(try? Data(contentsOf: folder.appendingPathComponent(path)), forKey: path)
        }
        return out
    }
}
