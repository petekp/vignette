extension AppDelegate {
    /// One map, so Send submits through the same connections it lists.
    static let connections: [AgentClient: any AgentConnection] = [
        .claude: ClaudeCodeConnection(), .codex: CodexConnection(), .antigravity: AntigravityConnection(),
    ]
}
