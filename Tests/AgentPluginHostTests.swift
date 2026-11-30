import XCTest

final class PluginToolCalls: @unchecked Sendable {
    var made: [[String]] = []
    var environments: [[String: String]] = []
}

func stubbedPluginHost(_ client: AgentClient, root: URL, home: URL, calls: PluginToolCalls, tool: String? = "/bin/tool",
                       answer: @escaping ([String]) -> (Int32, String) = { _ in (0, "") }) -> PluginHost {
    var host = PluginHost(client: client, root: root, home: home, binary: { tool })
    host.run = { _, arguments, _, environment in
        calls.made.append(arguments)
        calls.environments.append(environment)
        let (status, output) = answer(arguments)
        return (status, output, false)
    }
    return host
}

final class AgentPluginHostTests: XCTestCase {
    var dir: URL!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("vignette-plugin-host-\(UUID().uuidString)")
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: dir)
    }

    func host(_ client: AgentClient, root: URL, calls: PluginToolCalls, tool: String? = "/bin/tool",
              answer: @escaping ([String]) -> (Int32, String) = { _ in (0, "") }) -> PluginHost {
        stubbedPluginHost(client, root: root, home: dir, calls: calls, tool: tool, answer: answer)
    }

    func testATestLaunchUsesOnlyTheSessionToolItIsGiven() {
        let found = { "/Users/p/.vite-plus/bin/codex" }
        XCTAssertEqual(AgentTools.forSessions("VIGNETTE_CODEX", environment: [:], otherwise: found), found())
        XCTAssertNil(AgentTools.forSessions("VIGNETTE_CODEX", environment: ["VIGNETTE_SETTINGS": "/tmp/s.json"], otherwise: found))
        XCTAssertEqual(AgentTools.forSessions("VIGNETTE_CODEX", environment: ["VIGNETTE_SETTINGS": "/tmp/s.json", "VIGNETTE_CODEX": "/tmp/fake-codex"],
                                              exists: { $0 == "/tmp/fake-codex" }, otherwise: found), "/tmp/fake-codex")
        XCTAssertNil(AgentTools.forSessions("VIGNETTE_CODEX", environment: ["VIGNETTE_SETTINGS": "/tmp/s.json", "VIGNETTE_CODEX": "/tmp/gone"],
                                            exists: { _ in false }, otherwise: found))
        XCTAssertNil(AgentTools.forSessions("VIGNETTE_CODEX", environment: ["VIGNETTE_SETTINGS": "/tmp/s.json", "VIGNETTE_CODEX": "codex"],
                                            exists: { _ in true }, otherwise: found))
        XCTAssertEqual(HerdrLauncher.claudeToRun(environment: [:], exists: { _ in false }), "claude")
        XCTAssertNil(HerdrLauncher.claudeToRun(environment: ["VIGNETTE_SETTINGS": "/tmp/s.json"], exists: { _ in true }))
        XCTAssertEqual(HerdrLauncher.claudeToRun(environment: ["VIGNETTE_SETTINGS": "/tmp/s.json", "VIGNETTE_CLAUDE": "/tmp/fake-claude"],
                                                 exists: { $0 == "/tmp/fake-claude" }), "/tmp/fake-claude")
        for (client, variable) in [(AgentClient.claude, "VIGNETTE_CLAUDE"), (.codex, "VIGNETTE_CODEX"), (.antigravity, "VIGNETTE_AGY")] {
            XCTAssertNil(PluginHost.binary(for: client, environment: ["VIGNETTE_SETTINGS": "/tmp/s.json"], exists: { _ in true }))
            XCTAssertEqual(PluginHost.binary(for: client, environment: ["VIGNETTE_SETTINGS": "/tmp/s.json", variable: "/tmp/fake"],
                                             exists: { _ in true }), "/tmp/fake")
        }
    }

    func testInstallRunsEachAgentsCommands() {
        let folder = URL(fileURLWithPath: "/m")
        let claude = PluginToolCalls(), codex = PluginToolCalls(), antigravity = PluginToolCalls()
        let gemini = dir.appendingPathComponent(".gemini/config")
        XCTAssertEqual(host(.antigravity, root: gemini, calls: antigravity).install(from: folder).outcome, .installed)
        XCTAssertEqual(host(.antigravity, root: gemini, calls: antigravity).update(from: folder).outcome, .updated)
        XCTAssertEqual(host(.antigravity, root: gemini, calls: antigravity).remove().outcome, .removed)
        XCTAssertEqual(antigravity.made, [["plugin", "install", "/m/antigravity/vignette"], ["plugin", "install", "/m/antigravity/vignette"],
                                          ["plugin", "uninstall", "vignette"]])
        XCTAssertEqual(antigravity.environments.first, ["HOME": dir.path])
        let elsewhere = PluginToolCalls()
        _ = host(.antigravity, root: URL(fileURLWithPath: "/elsewhere/.gemini/config"), calls: elsewhere).install(from: folder)
        XCTAssertEqual(elsewhere.environments.first, ["HOME": "/elsewhere"])
        XCTAssertEqual(host(.claude, root: dir.appendingPathComponent(".claude"), calls: claude).install(from: folder).outcome, .installed)
        XCTAssertEqual(claude.made, [["plugin", "marketplace", "add", "/m"], ["plugin", "install", "vignette@vignette", "--scope", "user"]])
        XCTAssertEqual(host(.codex, root: dir.appendingPathComponent(".codex"), calls: codex).install(from: folder).outcome, .installed)
        XCTAssertEqual(codex.made, [["plugin", "marketplace", "add", "/m"], ["plugin", "add", "vignette@vignette"]])
    }

    /// A config folder other than the default is named to the tool, and HOME is always the app's, so
    /// a test copy on a scratch home never installs into the real one.
    func testTheToolIsToldWhichConfigFolder() {
        let calls = PluginToolCalls()
        let root = dir.appendingPathComponent("elsewhere/.claude")
        _ = host(.claude, root: root, calls: calls).update(from: root)
        XCTAssertEqual(calls.environments.first?["CLAUDE_CONFIG_DIR"], root.path)
        XCTAssertEqual(calls.environments.first?["HOME"], dir.path)
    }

    /// A failure stops at that step and carries the tool's own words.
    func testAFailedStepStopsAndSaysWhy() {
        let calls = PluginToolCalls()
        let result = host(.codex, root: dir, calls: calls) { $0[1] == "marketplace" ? (1, "marketplace is broken") : (0, "") }
            .install(from: dir)
        XCTAssertEqual(result.outcome, .failed)
        XCTAssertTrue(result.detail.contains("marketplace is broken"), result.detail)
        XCTAssertEqual(calls.made.count, 1)
    }

    /// Removing a plugin that is already gone is the state asked for.
    func testRemovingWhatIsGoneSucceeds() {
        let calls = PluginToolCalls()
        let result = host(.claude, root: dir, calls: calls) { _ in (1, "Plugin \"vignette@vignette\" not found in installed plugins") }.remove()
        XCTAssertEqual(result.outcome, .removed)
        XCTAssertEqual(calls.made.count, 2)
    }

    func testNoToolIsItsOwnOutcome() {
        XCTAssertEqual(host(.claude, root: dir, calls: PluginToolCalls(), tool: nil).install(from: dir).outcome, .noTool)
    }

    /// The two tools list their plugins in different shapes, and may print a notice first.
    func testInstalledVersionFromEachList() {
        let claude = Data("[{\"id\":\"other@x\",\"version\":\"1\"},{\"id\":\"vignette@vignette\",\"version\":\"6.0.0\"}]".utf8)
        XCTAssertEqual(PluginHost.version(of: "vignette@vignette", inList: claude, client: .claude), "6.0.0")
        let codex = Data("A notice\n{\"installed\":[{\"pluginId\":\"vignette@vignette\",\"version\":\"5.0.0\"}],\"available\":[]}".utf8)
        XCTAssertEqual(PluginHost.version(of: "vignette@vignette", inList: codex, client: .codex), "5.0.0")
        XCTAssertNil(PluginHost.version(of: "vignette@vignette", inList: Data("[]".utf8), client: .claude))
        let antigravity = Data("[{\"name\":\"vignette\",\"enabled\":true,\"version\":\"6.1.0\",\"skills\":[\"vignette\"]}]".utf8)
        XCTAssertEqual(PluginHost.version(of: "vignette", inList: antigravity, client: .antigravity), "6.1.0")
    }
}
