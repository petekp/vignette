import XCTest

final class ClaudeReadRuleTests: XCTestCase {
    func testASettingsFileThatCannotBeReadIsLeftAsItWas() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("claude-read-rule-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let file = ClaudeReadRule.settingsFile(in: root)
        let kept = #"{"model": "opus"}"#
        try kept.write(to: file, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: file.path)
        XCTAssertThrowsError(try ClaudeReadRule.set(true, in: root, rule: "Read(~/image.png)"))
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: file.path)
        XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), kept)
    }

    func testTheRuleJoinsTheOtherSettingsAndAMissingFileIsMade() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("claude-read-rule-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let rule = "Read(~/image.png)"
        XCTAssertTrue(try ClaudeReadRule.set(true, in: root, rule: rule))
        XCTAssertTrue(ClaudeReadRule.isSet(in: root, rule: rule))
        let file = ClaudeReadRule.settingsFile(in: root)
        try #"{"model": "opus", "permissions": {"allow": ["Read(~/a)"]}}"#.write(to: file, atomically: true, encoding: .utf8)
        XCTAssertTrue(try ClaudeReadRule.set(true, in: root, rule: rule))
        let settings = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        XCTAssertEqual(settings["model"] as? String, "opus")
        XCTAssertEqual((settings["permissions"] as? [String: [String]])?["allow"], ["Read(~/a)", rule])
    }
}
