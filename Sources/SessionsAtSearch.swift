/// What the menu an `@` searches is built from.
struct SearchableSessions: Equatable {
    var sessions: [AgentDestination]
    var target: AgentDestination?
    var targetNotFirst = false
    /// The agents that answer on the screen, ahead of the sessions.
    var onScreen: [SessionMenu.Row] = []

    var menu: SessionMenu.Menu {
        SessionMenu.menu(sessions, destination: target, targetNotFirst: targetNotFirst).leading(with: onScreen)
    }
}

/// The menu a search looks through, kept from key to key and built again once it would come from other sessions
/// or another target.
struct MenuAtSearch {
    private var kept: (sessions: SearchableSessions, menu: SessionMenu.Menu)?

    mutating func menu(of sessions: SearchableSessions) -> SessionMenu.Menu {
        if let kept, kept.sessions == sessions { return kept.menu }
        let menu = sessions.menu
        kept = (sessions, menu)
        return menu
    }
}
