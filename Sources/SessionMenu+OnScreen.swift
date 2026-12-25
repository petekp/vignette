extension SessionMenu {
    static let onScreen = "On the screen"

    /// The row of `agent`, which answers a live comment on the screen, called `name` there.
    static func row(onScreen agent: AgentClient, name: String, tooltip: String) -> Row {
        Row(pick: .onScreen(agent), title: name, details: "", activity: nil, tooltip: tooltip)
    }
}

extension SessionMenu.Menu {
    /// The menu with the agents that answer on the screen, `agents`, ahead of every session, under a header of their own.
    func leading(with agents: [SessionMenu.Row]) -> SessionMenu.Menu {
        guard !agents.isEmpty else { return self }
        let group = SessionMenu.Group(header: SessionMenu.onScreen, key: SessionMenu.onScreen, rows: agents)
        let first = Dictionary(uniqueKeysWithValues: agents.enumerated().map { ($1.id, $0 - agents.count) })
        return SessionMenu.Menu(top: [group] + top, projects: projects, everyone: [group] + everyone,
                                rank: rank.merging(first) { _, agent in agent })
    }
}
