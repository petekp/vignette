import AppKit

extension LiveNotePopover {
    /// Where the note's words go when the person presses Return.
    enum Target: Equatable {
        /// An agent Vignette keeps running, which draws its answer on the screen (`LiveResponders`).
        case responder(AgentClient)
        /// A working session, through Send.
        case session(AgentDestination)

        var session: AgentDestination? {
            if case .session(let destination) = self { return destination }
            return nil
        }

        var responder: AgentClient? {
            if case .responder(let client) = self { return client }
            return nil
        }

        /// How `[live-ink] note target` names it.
        var logName: String { responder.map { "responder agent=\($0.rawValue)" } ?? "session" }

        /// The agent the words go to: the responder's, or the session's.
        var agent: AgentClient {
            switch self {
            case .responder(let client): client
            case .session(let destination): destination.client
            }
        }
    }

    /// The target a note was sent to, and when.
    struct Sent {
        var target: Target
        let at: Date
        /// `DestinationChoice.NoteFacts.passedOver`, for the next note.
        var passedOver: String?

        /// `row` started `session`: a note sent to the row is remembered as the session.
        mutating func replace(_ row: AgentDestination, with session: AgentDestination) {
            if target == .session(row) { target = .session(session) }
        }
    }

    /// An agent a note can be aimed at, as live ink offers it.
    struct Responder: Equatable {
        let client: AgentClient
        /// What the note calls it.
        let name: String
        /// Why it cannot answer, or nil when it can.
        let problem: String?
        /// Whether the note may be aimed at it: false while it is not installed or not signed in.
        let canPick: Bool

        /// Claude, able to answer, as setup's note offers it.
        static let claude = Responder(client: .claude, name: "Claude", problem: nil, canPick: true)
        /// Codex, as setup's note offers it where only Codex can answer.
        static let codex = Responder(client: .codex, name: "Codex", problem: nil, canPick: true)

        /// `agent`, able to answer, as setup's note offers it.
        static func able(_ agent: AgentClient) -> Responder { agent == .codex ? .codex : .claude }
    }

    /// What a note's target starts on, and why: the sessions listed, the note's own pick, and what it
    /// knows of where its ink is. Each change resolves the start again (`resolve`).
    struct TargetChoice {
        /// The session of the target the note before went to, which a new note starts from.
        let remembered: AgentDestination?
        /// The target picked by hand on this note. Only the person changes it: a hand-picked session
        /// missing from a list shows the responder, and comes back when a later list has it.
        var handPick: Target?
        var facts: DestinationChoice.NoteFacts
        /// The list shown, which a change in what the responders can do or in `facts` resolves again.
        private(set) var candidates: DestinationChoice.Candidates?
        /// The rule the target started on, until the person picks by hand.
        private(set) var reason: DestinationChoice.NoteStart
        /// The start has been logged, which it is once per note.
        var logged = false

        init(starting target: Target, facts: DestinationChoice.NoteFacts = .init()) {
            remembered = target.session
            self.facts = facts
            reason = target.session == nil && facts.rememberedAt == nil ? .responder : .noteBefore
        }

        /// The session in Herdr's focused pane, when the note is on Herdr's window and goes to `target` instead.
        func passedOver(by target: Target) -> String? {
            guard facts.onHerdr, let candidates,
                  let focused = DestinationChoice.herdrFocused(in: candidates.destinations, herdr: candidates.herdr) else { return nil }
            return focused.id == target.session?.id ? nil : focused.id
        }

        /// Takes `candidates` when they may replace the list (`DestinationChoice.replacesList`).
        mutating func take(_ candidates: DestinationChoice.Candidates) -> Bool {
            guard DestinationChoice.replacesList(candidates.complete, over: self.candidates?.complete == true) else { return false }
            self.candidates = candidates
            return true
        }

        /// The target to show, and the sessions its menu lists, once a list has come.
        mutating func resolve(conversing: AgentClient?, responders: [Responder]) -> (target: Target, sessions: [AgentDestination])? {
            guard let candidates else { return nil }
            let found = DestinationChoice.noteTarget(in: candidates, remembered: remembered, handPick: handPick,
                                                     facts: facts, conversing: conversing, responders: responders)
            if handPick == nil { reason = found.reason }
            return (found.target, found.sessions)
        }
    }

    /// What a note aimed at `responder` says when it cannot answer: why, then the agent that can
    /// answer instead, when one can.
    static func problem(of responder: Responder?, among responders: [Responder]) -> String? {
        guard let responder, let problem = responder.problem else { return nil }
        guard let other = responders.first(where: { $0.client != responder.client && $0.canPick && $0.problem == nil }) else { return problem }
        return "\(problem) \(other.name) can answer instead."
    }

    /// The menu's row for `responder`: picked by `action`, except while it cannot be picked, when the
    /// row has no action and says why under its name.
    static func item(for responder: Responder, selected: Bool, action: Selector, target: AnyObject) -> NSMenuItem {
        // A menu enables any item with an action, so a row that cannot be picked has none.
        let item = NSMenuItem(title: "\(responder.name), on the screen", action: responder.canPick ? action : nil, keyEquivalent: "")
        SessionMenu.showLogo(of: responder.client, on: item)
        item.state = selected ? .on : .off
        item.representedObject = responder.client.rawValue
        item.target = target
        if let problem = responder.problem {
            item.toolTip = problem
            SessionMenu.setSubtitle(problem, on: item)
        }
        return item
    }

    /// The menu's row for a session, picked by `action`.
    static func item(for row: SessionMenu.Row, selected: Bool, action: Selector, target: AnyObject) -> NSMenuItem {
        let item = SessionMenu.item(for: row, selected: selected)
        item.action = action
        item.target = target
        item.representedObject = row.destination
        return item
    }

    /// Where a menu of `size` opens: under the target's `button`, or beside the note's `body` when the
    /// `visible` screen has no room below it, so it never covers the words being typed. In AppKit's
    /// screen points, the menu's top-left corner.
    static func menuPoint(_ size: CGSize, under button: CGRect, beside body: CGRect, on visible: CGRect) -> CGPoint {
        let point = CGPoint(x: button.minX, y: button.minY - menuGap)
        guard point.y - size.height < visible.minY + menuGap else { return point }
        let left = body.minX - menuGap - size.width
        return CGPoint(x: left >= visible.minX + menuGap ? left : body.maxX + menuGap,
                       y: max(visible.minY + menuGap, button.minY) + size.height)
    }

    /// Between the target and its list, and between the list and the screen's edge, in points.
    private static let menuGap: CGFloat = 4
}
