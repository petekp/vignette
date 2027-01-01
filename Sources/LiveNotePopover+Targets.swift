import AppKit

extension LiveNotePopover {
    // MARK: Targets

    /// The sessions after the responder, from answers `DestinationChoice` lets in.
    func setSessions(_ candidates: DestinationChoice.Candidates) {
        let wereComing = sessionsAreComing
        guard !sent, !closing, choice.take(candidates) else { return }
        resolve()
        if wereComing, !sessionsAreComing { answerWaitingReturn() }
    }

    /// What the note knows of where its ink is, which resolves its start again.
    var facts: DestinationChoice.NoteFacts {
        get { choice.facts }
        set { if !sent, !closing, newValue != choice.facts { choice.facts = newValue; resolve() } }
    }

    func resolve() {
        guard !sent, !closing, let (found, listed) = choice.resolve(conversing: conversing, responders: responders) else { return }
        sessions = listed
        if found == target { wordTarget() } else { show(found) }
        search.sessionsChanged()
    }

    /// Words the target's button and `targetTitle` over the sessions listed now, which a session's
    /// words depend on (`SessionMenu.row`).
    func wordTarget() {
        switch target {
        case .responder(let client):
            let name = responders.first { $0.client == client }?.name ?? client.label
            content.session.show(logo: Agent.logo(for: client.rawValue), title: name)
            content.session.toolTip = responder.map(tooltip) ?? Self.tooltip(name)
            content.session.setAccessibilityLabel("Goes to \(name)")
            targetTitle = name
        case .session(let destination):
            let row = SessionMenu.row(of: destination, among: sessions)
            content.session.show(logo: Agent.logo(for: destination.client.rawValue), title: row.title)
            content.session.toolTip = row.tooltip
            content.session.setAccessibilityLabel("Goes to \(row.title)")
            targetTitle = SessionMenu.cardTitle(of: row)
        }
    }

    /// What the empty note says: what Return does with its target.
    func showPlaceholder() {
        let prompt = voice != nil ? "" : NoteContent.prompt(to: responder, problem: Self.problem(of: responder, among: responders),
                                                            speechProblem: speechProblem)
        content.showPrompt(prompt, fading: revealed)
        refit()
    }

    /// Why `responder` cannot answer, or where it does.
    func tooltip(of responder: Responder) -> String { Self.problem(of: responder, among: responders) ?? Self.tooltip(responder.name) }
    private static func tooltip(_ name: String) -> String { "\(name) answers on the screen." }

    /// The responder the note is aimed at, as offered.
    private var responder: Responder? { responders.first { $0.client == target.responder } }

    /// Opens the list of targets where `menuPoint` puts it.
    func showTargets() {
        guard let window = content.window else { return }
        self.search.leave()
        onTargetsOpening?()
        let menu = NSMenu()
        for responder in responders {
            menu.addItem(Self.item(for: responder, selected: target.responder == responder.client, action: #selector(pickTarget(_:)), target: self))
        }
        var search: SessionMenuSearch?
        if !sessions.isEmpty {
            menu.addItem(.separator())
            search = SessionMenu.add(SessionMenu.menu(sessions, destination: target.session), to: menu) { [self] row in
                Self.item(for: row, selected: target.session?.id == row.id, action: #selector(pickTarget(_:)), target: self)
            }
        }
        let button = window.convertToScreen(content.session.convert(content.session.bounds, to: nil))
        let point = Self.menuPoint(menu.size, under: button, beside: hanging.panel.bodyOnScreen ?? window.frame, on: window.screen?.visibleFrame ?? .zero)
        menuOpen = true
        content.session.showMenu(open: true)
        withExtendedLifetime(search) { _ = menu.popUp(positioning: nil, at: point, in: nil) }
        content.session.showMenu(open: false)
        menuOpen = false
        guard !closing else { return }
        takesKeys(window)
        content.focusField()
        // Making the field first responder selects its words; the caret goes back to their end.
        content.field.currentEditor()?.selectedRange = NSRange(location: (content.field.stringValue as NSString).length, length: 0)
    }

    /// The sessions Tab steps through after the responders, in the menu's order. The submenu's are
    /// left out: Tab goes through a short list.
    private var menuSessions: [AgentDestination] {
        sessions.isEmpty ? [] : SessionMenu.menu(sessions, destination: target.session).topRows.compactMap(\.destination)
    }

    /// Tab, or Shift+Tab with `backward`: the target after this one in the menu's order, or the one
    /// before, round from either end.
    func step(backward: Bool) {
        let order: [Target] = responders.map { .responder($0.client) } + menuSessions.map { .session($0) }
        guard order.count > 1 else { return }
        // By id, since a session's other fields change as its list is read again.
        let index = order.firstIndex { $0.session?.id == target.session?.id && $0.responder == target.responder } ?? 0
        pick(order[(index + (backward ? order.count - 1 : 1)) % order.count])
    }

    @objc private func pickTarget(_ item: NSMenuItem) {
        // The destination travels with the item, so a session that ended while the menu was open is
        // still the target and the send says it ended, rather than falling back to the responder.
        if let picked = item.representedObject as? AgentDestination {
            pick(.session(sessions.first { $0.id == picked.id } ?? picked))
        } else if let client = (item.representedObject as? String).flatMap(AgentClient.init(rawValue:)) {
            pick(.responder(client))
        }
    }

    func pick(_ target: Target) {
        search.leave()
        logStart()
        show(target)
        choice.handPick = target
        Log.write("[live-ink] note target \(target.logName) reason=hand")
    }

    /// Logs once which rule the note started on, before the person picks or the note is sent.
    func logStart() {
        guard !choice.logged else { return }
        choice.logged = true
        Log.write("[live-ink] note target \(target.logName) reason=\(choice.reason.rawValue)")
    }
}
