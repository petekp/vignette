import AppKit

/// The `@` in a comment, which picks the question's target (`FieldAtSearch`).
extension LiveNotePopover: AtSearchHost {
    var messageText: NSTextView? { content.field.currentEditor() as? NSTextView }

    var storedMessage: String {
        get { content.field.stringValue }
        set {
            content.field.stringValue = newValue
            refit()
        }
    }

    var messageLimit: Int? { nil }
    var lettersStart: Int? { nil }
    var canSearchFromMessage: Bool { !sent && !closing && !standsAside && !menuOpen }

    /// The agents that can answer on the screen, then the sessions, in the order the target's menu has them.
    var searchableSessions: SearchableSessions {
        let agents = responders.filter(\.canPick).map { responder in
            SessionMenu.row(onScreen: responder.client, name: responder.name, tooltip: tooltip(of: responder))
        }
        return SearchableSessions(sessions: sessions, target: target.session, onScreen: agents)
    }

    var targetRowID: String? {
        let pick: SessionMenu.Row.Pick = switch target {
        case .responder(let client): .onScreen(client)
        case .session(let destination): .session(destination)
        }
        return SessionMenu.Row.id(of: pick)
    }

    /// Under the comment, or over it, from the target's left edge: the list never covers its words.
    var listPlace: (place: SessionList.Place, window: NSWindow)? {
        guard let window = content.window else { return nil }
        let body = window.convertToScreen(content.convert(content.bounds, to: nil))
        let button = window.convertToScreen(content.session.convert(content.session.bounds, to: nil))
        let hung = NSRect(x: button.minX, y: body.minY, width: button.width, height: body.height)
        return (SessionList.Place(target: hung, boxBelow: 0, visible: window.screen?.visibleFrame ?? .infinite), window)
    }

    func searchChanged(isOpen: Bool) {
        listFollowing.forEach(NotificationCenter.default.removeObserver)
        listFollowing = []
        hanging.onChange = isOpen ? { [weak self] in self?.search.placeList() } : nil
        spellingWhileSearching?.restore()
        spellingWhileSearching = nil
        if !isOpen { keepWordsAfterWaitingReturn() }
        guard isOpen, let window = content.window else { return }
        spellingWhileSearching = messageText.map(SpellingAsTyped.init)
        // The search places its list after this.
        DispatchQueue.main.async { [weak self] in
            guard let self, self.search.open != nil else { return }
            self.search.list.panel.passOverInWindowScreenshots()
        }
        listFollowing = [NotificationCenter.default.addObserver(forName: NSWindow.didMoveNotification, object: window, queue: nil) { [weak self] _ in
            MainActor.assumeIsolated { self?.search.placeList() }
        }]
    }

    func messageTypingEnded() { messageText?.breakUndoCoalescing() }

    func choose(_ row: SessionMenu.Row, from listed: [SessionMenu.Row]?, caretAt place: Int?) {
        switch row.pick {
        case .session(let destination): pick(.session(sessions.first { $0.id == destination.id } ?? destination))
        case .onScreen(let client): pick(.responder(client))
        }
        if let place { messageText?.putCaret(at: place) }
        onPicked?()
    }

    func keepTarget(caretAt place: Int) {
        pick(target)
        messageText?.putCaret(at: place)
        onPicked?()
    }

    func returnInMessage() {
        if !returnWaits(command: false) { returnNow(command: false) }
    }

    /// ⌘Return in the field, or a Return with no list open.
    func sendFromMessage(command: Bool) {
        if !returnWaits(command: command) { returnNow(command: command) }
    }

    /// Return picks from the open list or sends, and ⌘Return, with `command`, picks the highlighted session and sends.
    func returnNow(command: Bool) {
        if !command, search.takeReturn() { return }
        if search.settleBeforeSending() { onReturn?(command) }
    }

    /// The words changed: an `@` just typed where a word would start lists the sessions.
    func searchFromTypedAt() {
        guard let key = keyUnderWay, key.typesAt, let text = messageText else { return }
        if key.isARepeat { return search.dropRepeatedAt() }
        // Nothing says whether the search has heard of the change yet, and a session named before this `@` is still to be picked.
        search.read(edited: true)
        let place = text.selectedRange().location - 1
        if place >= 0, text.typedAt(place), AtSearch.canStart(in: text.string, at: place) { search.start(at: place) }
    }

    /// Picks the row of the open list at `point`, in global top-left points. False when the list is not there.
    func pressList(at point: CGPoint) -> Bool {
        guard hasList(at: point) else { return false }
        if let row = search.list.row(at: point) { search.pickClicked(row) }
        return true
    }

    func hasList(at point: CGPoint) -> Bool { search.open != nil && search.list.globalFrame.contains(point) }
}

/// The text view's spelling correction, off while the words typed in it are a search.
@MainActor
struct SpellingAsTyped {
    private weak var text: NSTextView?
    private let corrects: Bool

    init(in text: NSTextView) {
        self.text = text
        corrects = text.isAutomaticSpellingCorrectionEnabled
        text.isAutomaticSpellingCorrectionEnabled = false
    }

    func restore() { text?.isAutomaticSpellingCorrectionEnabled = corrects }
}
