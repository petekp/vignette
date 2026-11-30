import Foundation

extension AgentPlugin {
    /// Writes the marketplace the agents install from: `template` with `skill` in it, the inbox path
    /// the scripts read, the requests folder the skill's reply helper takes tickets from, `app` and
    /// `marketplace`, the URL scheme, in the push helper, and `marketplace` as both lists' name. The
    /// skill is written for Vignette, so it is rewritten to name this copy: `app`, its scheme, `log`,
    /// its log, and `settings`, its settings file (`retarget`). `personHome` is the folder the skill writes as `~`.
    /// It is assembled beside `folder` and swapped in whole, so an agent never reads half of it.
    /// Returns whether anything changed.
    @discardableResult
    static func stage(template: URL, skill: URL, into folder: URL, inboxRoot: URL, requestsRoot: URL, marketplace: String,
                      app: URL, log: URL, settings: URL, personHome: URL) throws -> Bool {
        let fileManager = FileManager.default
        let parent = folder.deletingLastPathComponent()
        let staging = parent.appendingPathComponent(".\(folder.lastPathComponent)-incoming")
        try fileManager.createDirectory(at: parent, withIntermediateDirectories: true)
        try? fileManager.removeItem(at: staging)
        do {
            try fileManager.copyItem(at: template, to: staging)
            let plugin = pluginFolder(in: staging)
            let skills = plugin.appendingPathComponent("skills")
            try fileManager.createDirectory(at: skills, withIntermediateDirectories: true)
            try fileManager.copyItem(at: skill, to: skills.appendingPathComponent(name))
            let scripts = skills.appendingPathComponent("\(name)/scripts")
            try fill("requests_root", with: requestsRoot.path, in: scripts.appendingPathComponent("reply"))
            try fill("app", with: app.path, in: scripts.appendingPathComponent("push"))
            try fill("scheme", with: marketplace, in: scripts.appendingPathComponent("push"))
            try retarget(skill: skills.appendingPathComponent(name), scheme: marketplace, app: app, log: log, settings: settings,
                         personHome: personHome)
            try Data((inboxRoot.path + "\n").utf8).write(to: plugin.appendingPathComponent("scripts/inbox-root"))
            try stageAntigravity(from: plugin, into: antigravityFolder(in: staging, name: marketplace), name: marketplace)
            for list in [".claude-plugin/marketplace.json", ".agents/plugins/marketplace.json"] {
                try rename(list: staging.appendingPathComponent(list), to: marketplace)
            }
            if SkillFiles.matches(source: staging, installed: folder) {
                try fileManager.removeItem(at: staging)
                return false
            }
            if fileManager.fileExists(atPath: folder.path) {
                _ = try fileManager.replaceItemAt(folder, withItemAt: staging)
            } else {
                try fileManager.moveItem(at: staging, to: folder)
            }
            return true
        } catch {
            try? fileManager.removeItem(at: staging)
            throw error
        }
    }

    /// Points the commands, log and settings file in each of the skill's Markdown files at this copy of
    /// the app. Left as written, a test copy's or a fork's agent would drive the real Vignette. Every
    /// `open -g` names `app` with `-a`: a bare `open` goes to the copy LaunchServices registered last,
    /// which on a Mac with another build of the app can be one that is not running, and it starts that
    /// build on the person's settings.
    private static func retarget(skill: URL, scheme: String, app: URL, log: URL, settings: URL, personHome: URL) throws {
        let home = personHome.path + "/"
        func written(_ file: URL) -> String {
            file.path.hasPrefix(home) ? "~/" + file.path.dropFirst(home.count) : file.path
        }
        let logPath = written(log)
        let settingsPath = written(settings)
        let quoted = "'" + app.path.replacingOccurrences(of: "'", with: "'\\''") + "'"
        let command = try NSRegularExpression(pattern: #"open -g ("?)vignette://"#)
        let aimedCommand = NSRegularExpression.escapedTemplate(for: "open -g -a \(quoted) ") + "$1vignette://"
        for path in try FileManager.default.subpathsOfDirectory(atPath: skill.path) where path.hasSuffix(".md") {
            let file = skill.appendingPathComponent(path)
            let text = try String(contentsOf: file, encoding: .utf8)
            let aimed = command.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text),
                                                         withTemplate: aimedCommand)
            try aimed.replacingOccurrences(of: "vignette://", with: "\(scheme)://")
                .replacingOccurrences(of: "~/Library/Logs/Vignette.log", with: logPath)
                .replacingOccurrences(of: "~/.config/vignette/settings.json", with: settingsPath)
                .write(to: file, atomically: true, encoding: .utf8)
        }
    }

    /// Writes `value` into a helper script's empty `<variable>=` line: the reply helper's requests
    /// folder, the push helper's app and URL scheme. A value the helper read from beside itself would
    /// follow `$0`, which the caller chooses. Written in place, the file keeps its executable bit.
    private static func fill(_ variable: String, with value: String, in script: URL) throws {
        let text = try String(contentsOf: script, encoding: .utf8)
        let line = "\n\(variable)=\n"
        guard text.contains(line) else {
            throw CocoaError(.fileReadCorruptFile,
                             userInfo: [NSLocalizedDescriptionKey: "\(script.lastPathComponent) has no \(variable) line"])
        }
        let quoted = "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
        try text.replacingOccurrences(of: line, with: "\n\(variable)=\(quoted)\n").write(to: script, atomically: false, encoding: .utf8)
    }

    /// Antigravity's plugin, from the staged one: Claude Code's manifest under the plugin's name, and the
    /// skill as it was staged. The root `plugin.json` is not used: its `$schema` has Antigravity read
    /// it as an Agent Plugins plugin and run its hooks, which are Claude Code's.
    private static func stageAntigravity(from plugin: URL, into folder: URL, name: String) throws {
        let data = try Data(contentsOf: plugin.appendingPathComponent(".claude-plugin/plugin.json"))
        guard var manifest = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw CocoaError(.fileReadCorruptFile, userInfo: [NSLocalizedDescriptionKey: "the plugin's .claude-plugin/plugin.json is not an object"])
        }
        manifest["name"] = name
        let skills = folder.appendingPathComponent("skills")
        try FileManager.default.createDirectory(at: skills, withIntermediateDirectories: true)
        try JSONSerialization.data(withJSONObject: manifest, options: [.prettyPrinted, .sortedKeys])
            .write(to: folder.appendingPathComponent("plugin.json"))
        try FileManager.default.copyItem(at: plugin.appendingPathComponent("skills/\(self.name)"),
                                         to: skills.appendingPathComponent(self.name))
    }

    /// Sets a marketplace list's top-level `name`.
    private static func rename(list: URL, to marketplace: String) throws {
        let data = try Data(contentsOf: list)
        guard var object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
        guard object["name"] as? String != marketplace else { return }
        object["name"] = marketplace
        try JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys]).write(to: list)
    }
}
