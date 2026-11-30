import XCTest

/// Every folder here is temporary, and no agent's tool runs: the hosts get a `run` that records the
/// command and answers as the tool would. The installer takes its folders as parameters so a test
/// never reaches ~/.claude or ~/.codex.
final class AgentPluginTests: XCTestCase {
    var dir: URL!
    var template: URL!
    var skill: URL!
    var staged: URL!
    var inboxes: URL!
    var requests: URL!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("vignette-plugin-\(UUID().uuidString)")
        template = dir.appendingPathComponent("bundle/agent-plugin")
        skill = dir.appendingPathComponent("bundle/vignette")
        staged = dir.appendingPathComponent("support/agent-plugin")
        inboxes = dir.appendingPathComponent("support/claude-sessions")
        requests = dir.appendingPathComponent("support/requests")
        try write("{\"name\": \"vignette\", \"plugins\": []}", to: template.appendingPathComponent(".claude-plugin/marketplace.json"))
        try write("{\"name\": \"vignette\", \"plugins\": []}", to: template.appendingPathComponent(".agents/plugins/marketplace.json"))
        try write("{\"name\": \"vignette\", \"version\": \"6.0.0\"}",
                  to: template.appendingPathComponent("plugins/vignette/.claude-plugin/plugin.json"))
        try write("#!/bin/sh\n", to: template.appendingPathComponent("plugins/vignette/scripts/inbox.sh"))
        try write("---\nname: vignette\n---\n", to: skill.appendingPathComponent("SKILL.md"))
        try write("#!/bin/sh\nrequests_root=\n", to: skill.appendingPathComponent("scripts/reply"))
        try write("#!/bin/sh\napp=\nscheme=\n", to: skill.appendingPathComponent("scripts/push"))
        for script in ["reply", "push"] {
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: skill.appendingPathComponent("scripts/\(script)").path)
        }
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: dir)
    }

    func write(_ text: String, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try text.write(to: url, atomically: true, encoding: .utf8)
    }

    private func read(_ url: URL) throws -> String { try String(contentsOf: url, encoding: .utf8) }

    private func stage(marketplace: String = "vignette",
                       app: URL = URL(fileURLWithPath: "/Applications/Vignette.app"),
                       log: URL = URL(fileURLWithPath: "/Users/someone/Library/Logs/Vignette.log"),
                       settings: URL = URL(fileURLWithPath: "/Users/someone/.config/vignette/settings.json")) throws -> Bool {
        try AgentPlugin.stage(template: template, skill: skill, into: staged, inboxRoot: inboxes, requestsRoot: requests,
                              marketplace: marketplace, app: app, log: log, settings: settings,
                              personHome: URL(fileURLWithPath: "/Users/someone"))
    }

    // MARK: The marketplace

    /// The scripts find the inboxes through `inbox-root`, and the agents find the skill in the plugin,
    /// so a copy missing either installs a plugin that delivers nothing or teaches nothing.
    func testStageWritesTheSkillAndTheInboxPath() throws {
        XCTAssertTrue(try stage())
        let plugin = AgentPlugin.pluginFolder(in: staged)
        XCTAssertEqual(try read(plugin.appendingPathComponent("skills/vignette/SKILL.md")), "---\nname: vignette\n---\n")
        XCTAssertEqual(try read(plugin.appendingPathComponent("scripts/inbox-root")), inboxes.path + "\n")
        let reply = plugin.appendingPathComponent("skills/vignette/scripts/reply")
        XCTAssertEqual(try read(reply), "#!/bin/sh\nrequests_root='\(requests.path)'\n")
        XCTAssertTrue(FileManager.default.isExecutableFile(atPath: reply.path))
        let push = plugin.appendingPathComponent("skills/vignette/scripts/push")
        XCTAssertEqual(try read(push), "#!/bin/sh\napp='/Applications/Vignette.app'\nscheme='vignette'\n")
        XCTAssertTrue(FileManager.default.isExecutableFile(atPath: push.path))
        XCTAssertEqual(AgentPlugin.version(inMarketplace: staged), "6.0.0")
    }

    func testStageWritesAntigravitysPluginWithTheSkillAloneUnderTheSchemesName() throws {
        try write("{\"$schema\": \"https://agent-plugins.org/x\", \"name\": \"vignette\", \"version\": \"6.0.0\"}",
                  to: template.appendingPathComponent("plugins/vignette/plugin.json"))
        XCTAssertTrue(try stage(marketplace: "vignette-fork"))
        let plugin = AgentPlugin.antigravityFolder(in: staged, name: "vignette-fork")
        let manifest = try JSONSerialization.jsonObject(with: Data(contentsOf: plugin.appendingPathComponent("plugin.json"))) as? [String: Any]
        XCTAssertEqual(manifest?["name"] as? String, "vignette-fork")
        XCTAssertEqual(manifest?["version"] as? String, "6.0.0")
        XCTAssertNil(manifest?["$schema"])
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: plugin.path).sorted(), ["plugin.json", "skills"])
        XCTAssertEqual(try read(plugin.appendingPathComponent("skills/vignette/scripts/reply")), "#!/bin/sh\nrequests_root='\(requests.path)'\n")
        XCTAssertEqual(try read(plugin.appendingPathComponent("skills/vignette/scripts/push")),
                       "#!/bin/sh\napp='/Applications/Vignette.app'\nscheme='vignette-fork'\n")
    }

    /// A fork's marketplace carries its own name, so its plugin id never collides with Vignette's.
    func testStageNamesBothListsForTheMarketplace() throws {
        XCTAssertTrue(try stage(marketplace: "vignette-fork"))
        for list in [".claude-plugin/marketplace.json", ".agents/plugins/marketplace.json"] {
            let object = try JSONSerialization.jsonObject(with: Data(contentsOf: staged.appendingPathComponent(list))) as? [String: Any]
            XCTAssertEqual(object?["name"] as? String, "vignette-fork", list)
        }
    }

    /// A test copy's or a fork's skill and push helper name its own URL scheme, log and settings
    /// file; left as written, its agent would drive the real Vignette. Every copy's commands name the
    /// copy itself, since a bare `open` can start another build of the app on the person's settings.
    func testStageNamesThisCopyOfTheAppInTheSkill() throws {
        try write("---\nname: vignette\n---\nRun `open -g vignette://help`, then `open -g \"vignette://state?tag=1\"`, "
                  + "and read `~/Library/Logs/Vignette.log` and `~/.config/vignette/settings.json`.\n",
                  to: skill.appendingPathComponent("SKILL.md"))
        try write("Run `open -g vignette://help`, then read `~/.config/vignette/settings.json`.\n",
                  to: skill.appendingPathComponent("references/checking.md"))
        XCTAssertTrue(try stage(marketplace: "vignette-e2e", app: URL(fileURLWithPath: "/tmp/Pete's builds/Vignette E2E.app"),
                                log: URL(fileURLWithPath: "/tmp/vignette-e2e/home/Library/Logs/Vignette E2E.log"),
                                settings: URL(fileURLWithPath: "/tmp/vignette-e2e/settings.json")))
        XCTAssertEqual(try read(AgentPlugin.pluginFolder(in: staged).appendingPathComponent("skills/vignette/SKILL.md")),
                       "---\nname: vignette\n---\nRun `open -g -a '/tmp/Pete'\\''s builds/Vignette E2E.app' vignette-e2e://help`, "
                       + "then `open -g -a '/tmp/Pete'\\''s builds/Vignette E2E.app' \"vignette-e2e://state?tag=1\"`, "
                       + "and read `/tmp/vignette-e2e/home/Library/Logs/Vignette E2E.log` and `/tmp/vignette-e2e/settings.json`.\n")
        XCTAssertEqual(try read(AgentPlugin.pluginFolder(in: staged).appendingPathComponent("skills/vignette/references/checking.md")),
                       "Run `open -g -a '/tmp/Pete'\\''s builds/Vignette E2E.app' vignette-e2e://help`, "
                       + "then read `/tmp/vignette-e2e/settings.json`.\n")
        XCTAssertEqual(try read(AgentPlugin.pluginFolder(in: staged).appendingPathComponent("skills/vignette/scripts/push")),
                       "#!/bin/sh\napp='/tmp/Pete'\\''s builds/Vignette E2E.app'\nscheme='vignette-e2e'\n")
    }

    func testStageWritesFilesInThePersonsHomeFromTheTilde() throws {
        try write("Read `~/Library/Logs/Vignette.log` and `~/.config/vignette/settings.json`.\n", to: skill.appendingPathComponent("SKILL.md"))
        let file = AgentPlugin.pluginFolder(in: staged).appendingPathComponent("skills/vignette/SKILL.md")
        XCTAssertTrue(try stage())
        XCTAssertEqual(try read(file), "Read `~/Library/Logs/Vignette.log` and `~/.config/vignette/settings.json`.\n")
        XCTAssertTrue(try stage(log: URL(fileURLWithPath: "/Users/someone/Library/Logs/Vignette Fork.log"),
                                settings: URL(fileURLWithPath: "/Users/someone/.config/vignette-fork/settings.json")))
        XCTAssertEqual(try read(file), "Read `~/Library/Logs/Vignette Fork.log` and `~/.config/vignette-fork/settings.json`.\n")
    }

    /// Launch updates the agents only when the copy changed, so an unchanged one has to say so.
    func testStageReportsWhetherAnythingChanged() throws {
        XCTAssertTrue(try stage())
        XCTAssertFalse(try stage())
        try write("---\nname: vignette\n---\nMore.\n", to: skill.appendingPathComponent("SKILL.md"))
        XCTAssertTrue(try stage())
        XCTAssertEqual(try read(AgentPlugin.pluginFolder(in: staged).appendingPathComponent("skills/vignette/SKILL.md")),
                       "---\nname: vignette\n---\nMore.\n")
    }

    // MARK: What the agents' settings say

    func testClaudeCodeSettingsSayWhetherThePluginIsOn() throws {
        let root = dir.appendingPathComponent(".claude")
        XCTAssertFalse(AgentPlugin.isInstalled(in: root, client: .claude, id: "vignette@vignette"))
        try write("{\"enabledPlugins\": {\"vignette@vignette\": true, \"other@x\": false}}", to: root.appendingPathComponent("settings.json"))
        XCTAssertTrue(AgentPlugin.isInstalled(in: root, client: .claude, id: "vignette@vignette"))
        try write("{\"enabledPlugins\": {\"vignette@vignette\": false}}", to: root.appendingPathComponent("settings.json"))
        XCTAssertFalse(AgentPlugin.isInstalled(in: root, client: .claude, id: "vignette@vignette"))
    }

    func testAntigravitysPluginsFolderAndConfigSayWhetherThePluginIsOn() throws {
        let root = dir.appendingPathComponent(".gemini/config")
        XCTAssertEqual(AgentPlugin.client(of: root, environment: [:]), .antigravity)
        XCTAssertFalse(AgentPlugin.isInstalled(in: root, client: .antigravity, antigravityName: "vignette"))
        try write("{}", to: root.appendingPathComponent("plugins/vignette/plugin.json"))
        XCTAssertTrue(AgentPlugin.isInstalled(in: root, client: .antigravity, antigravityName: "vignette"))
        try write("{\"plugins\": {\"vignette\": {\"enabled\": false}}}", to: root.appendingPathComponent("config.json"))
        XCTAssertFalse(AgentPlugin.isInstalled(in: root, client: .antigravity, antigravityName: "vignette"))
    }

    /// The table has to be the plugin's own: another plugin's `enabled = true` says nothing about it.
    func testCodexConfigSaysWhetherThePluginIsOn() {
        let config = """
        [marketplaces.vignette]
        source = "/x"

        [plugins."other@vignette"]
        enabled = true

        [plugins."vignette@vignette"]
        enabled = true
        """
        XCTAssertTrue(AgentPlugin.codexEnabled(id: "vignette@vignette", config: config))
        XCTAssertFalse(AgentPlugin.codexEnabled(id: "vignette@fork", config: config))
        XCTAssertFalse(AgentPlugin.codexEnabled(id: "vignette@vignette",
                                                config: "[plugins.\"vignette@vignette\"]\nenabled = false\n"))
    }

    // MARK: The skill from before the plugin

    /// A folder is what an older Vignette wrote and goes. A link is the person's own and stays, with
    /// its target untouched.
    func testOldSkillFolderGoesAndALinkStays() throws {
        let claude = dir.appendingPathComponent(".claude"), codex = dir.appendingPathComponent(".codex")
        try write("old", to: AgentPlugin.legacyEntry(in: claude).appendingPathComponent("SKILL.md"))
        try FileManager.default.createDirectory(at: codex.appendingPathComponent("skills"), withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: AgentPlugin.legacyEntry(in: codex), withDestinationURL: skill)

        XCTAssertEqual(AgentPlugin.removeLegacySkill(at: AgentPlugin.legacyEntry(in: claude), root: claude).outcome, .removed)
        XCTAssertEqual(AgentPlugin.legacySkill(at: AgentPlugin.legacyEntry(in: claude)), .none)
        XCTAssertEqual(AgentPlugin.removeLegacySkill(at: AgentPlugin.legacyEntry(in: codex), root: codex).outcome, .kept)
        XCTAssertEqual(AgentPlugin.legacySkill(at: AgentPlugin.legacyEntry(in: codex)), .link)
        XCTAssertTrue(FileManager.default.fileExists(atPath: skill.appendingPathComponent("SKILL.md").path))
    }

    // MARK: Launch

    func testAToolIsFoundUnderTheNewestNodeAndInTheShellsAnswer() throws {
        let home = dir.appendingPathComponent("home")
        for version in ["v9.11.2", "v22.1.0", "v18.20.4"] {
            try FileManager.default.createDirectory(at: home.appendingPathComponent(".nvm/versions/node/\(version)/bin"), withIntermediateDirectories: true)
        }
        let everywhere = AgentTools.path("claude", fixed: [], home: home.path) { $0.contains("/.nvm/") }
        XCTAssertEqual(everywhere, home.appendingPathComponent(".nvm/versions/node/v22.1.0/bin/claude").path, "the newest Node's, not the first listed")
        let shell = "Last login: Tue\nnvm: using node v22\n/Users/x/.nvm/versions/node/v22.1.0/bin/claude\n  /opt/tools/codex  \nclaude not found\n"
        XCTAssertEqual(AgentTools.parse(shell, names: ["claude", "codex"]),
                       ["claude": "/Users/x/.nvm/versions/node/v22.1.0/bin/claude", "codex": "/opt/tools/codex"])
        XCTAssertEqual(AgentTools.parsePath(shell + "\nVIGNETTE_SHELL_PATH=/a/bin:/usr/bin\n"), "/a/bin:/usr/bin")
    }

    /// npm installs a tool as a `#!/usr/bin/env node` script, with `node` in the same folder, and an
    /// app opened from Finder has no such folder on its `PATH`.
    func testAToolWhoseInterpreterIsBesideItRuns() throws {
        let bin = dir.appendingPathComponent("node/bin")
        try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
        let interpreter = bin.appendingPathComponent("fakenode"), tool = bin.appendingPathComponent("codex")
        try "#!/bin/sh\necho ran by fakenode\n".write(to: interpreter, atomically: true, encoding: .utf8)
        try "#!/usr/bin/env fakenode\n".write(to: tool, atomically: true, encoding: .utf8)
        for file in [interpreter, tool] { try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: file.path) }
        let linked = dir.appendingPathComponent("codex")
        try FileManager.default.createSymbolicLink(at: linked, withDestinationURL: tool)
        for binary in [tool.path, linked.path] {
            let result = try XCTUnwrap(Subprocess.run(binary, [], timeout: 5))
            XCTAssertEqual(result.status, 0, result.output)
            XCTAssertEqual(result.output.trimmingCharacters(in: .whitespacesAndNewlines), "ran by fakenode")
        }
    }

    func testATestLaunchNeverGetsThePersonsOwnAgentFolders() throws {
        let person = dir.appendingPathComponent("person"), scratch = dir.appendingPathComponent("scratch")
        for folder in [person, scratch] {
            for name in [".claude", ".codex", ".gemini/config"] {
                try FileManager.default.createDirectory(at: folder.appendingPathComponent(name), withIntermediateDirectories: true)
            }
        }
        let own = [person.appendingPathComponent(".claude"), person.appendingPathComponent(".codex"), person.appendingPathComponent(".gemini/config")]
        let test = ["VIGNETTE_SETTINGS": "/tmp/x/settings.json"]
        XCTAssertEqual(AgentPlugin.roots(home: person, environment: [:], personHome: person), own, "an ordinary launch")
        XCTAssertEqual(AgentPlugin.roots(home: person, environment: test, personHome: person), [])
        XCTAssertEqual(AgentPlugin.guarded(home: person, environment: test, personHome: person), own)
        XCTAssertEqual(AgentPlugin.roots(home: scratch, environment: test, personHome: person),
                       [scratch.appendingPathComponent(".claude"), scratch.appendingPathComponent(".codex"),
                        scratch.appendingPathComponent(".gemini/config")], "with CFFIXED_USER_HOME")
        XCTAssertEqual(AgentPlugin.roots(home: scratch, environment: test.merging(["CLAUDE_CONFIG_DIR": own[0].path]) { $1 }, personHome: person),
                       [scratch.appendingPathComponent(".codex"), scratch.appendingPathComponent(".gemini/config")],
                       "a config folder named in the environment is still the person's")
        let nested = own[1].appendingPathComponent("sub"), otherCase = URL(fileURLWithPath: own[0].path.uppercased())
        try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
        XCTAssertEqual(AgentPlugin.roots(home: scratch, environment: test.merging(["CODEX_HOME": nested.path, "CLAUDE_CONFIG_DIR": otherCase.path]) { $1 },
                                         personHome: person), [scratch.appendingPathComponent(".gemini/config")])
        XCTAssertEqual(AgentPlugin.claudeRoot(home: person, environment: [:], personHome: person), own[0])
        XCTAssertNil(AgentPlugin.claudeRoot(home: person, environment: test, personHome: person))
        XCTAssertNil(AgentPlugin.claudeRoot(home: scratch, environment: test.merging(["CLAUDE_CONFIG_DIR": own[0].path]) { $1 }, personHome: person))
        XCTAssertEqual(AgentPlugin.claudeRoot(home: scratch, environment: test, personHome: person), scratch.appendingPathComponent(".claude"))
    }
}
