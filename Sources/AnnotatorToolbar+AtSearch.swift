import AppKit

/// An `@` typed where a word would start in the message field, and the words after it, which search for
/// a session (`docs/rules/session-menu.md`). The words stay in the message until a session is picked.
struct AtSearch {
    /// The image whose message it is in (`Model.imageNumber`).
    let image: Int
    /// The message up to the `@`, with it, and the message after the search's words.
    private let before: String
    private let after: String
    /// What the words after the `@` find, and the row Return picks.
    var matches: SessionMenu.Matches

    var highlightedRow: SessionMenu.Row? { matches.highlightedRow }
    /// Only the `@` was typed, and no row was chosen: it asks for no other session than the bar's.
    var isAlone: Bool { matches.query.isEmpty && matches.highlighted == nil && !matches.highlightedClosed }
    /// The highlighted session, when the words are its whole title.
    var sessionNamedInFull: SessionMenu.Row? {
        highlightedRow.flatMap { !$0.destination.startsProcess && SessionMenu.isTitled($0, matches.query) ? $0 : nil }
    }

    /// `message` has an `@` at `place`, in UTF-16 units, as the field's text view counts.
    init?(typedAt place: Int, in message: String, image: Int, menu: SessionMenu.Menu, target: String? = nil) {
        let text = message as NSString
        guard place < text.length, text.substring(with: NSRange(location: place, length: 1)) == "@" else { return nil }
        self.image = image
        before = text.substring(to: place + 1)
        after = text.substring(from: place + 1)
        matches = SessionMenu.Matches(in: menu, stateToo: false, target: target)
    }

    /// Whether a word would start at `place`: the message's start, or after a space or a line break.
    static func canStart(in message: String, at place: Int) -> Bool {
        guard place > 0 else { return true }
        let text = message as NSString
        guard place <= text.length, let before = UnicodeScalar(text.character(at: place - 1)) else { return false }
        return CharacterSet.whitespacesAndNewlines.contains(before)
    }

    /// Whether `query` is the message's own words and no search: it starts with a space, holds a line
    /// break, or a space was typed and no session matches.
    static func ends(_ query: String, in menu: SessionMenu.Menu) -> Bool {
        if query.first?.isWhitespace == true || query.contains(where: \.isNewline) { return true }
        return query.last?.isWhitespace == true && SessionMenu.Matches.groups(for: query, in: menu, stateToo: false).isEmpty
    }

    /// Whether the selection is within the words after the `@`.
    func holds(_ selection: NSRange, in message: String) -> Bool {
        guard let range = range(in: message) else { return false }
        return selection.location > range.location && NSMaxRange(selection) <= NSMaxRange(range)
    }

    /// The words after the `@` in `message`, or nil once the `@` or the words around the search have changed.
    func words(in message: String) -> String? {
        guard let range = range(in: message) else { return nil }
        return (message as NSString).substring(with: NSRange(location: range.location + 1, length: range.length - 1))
    }

    /// Where the `@` and its words are in `message`, which a pick takes out.
    func range(in message: String) -> NSRange? {
        let text = message as NSString
        let start = (before as NSString).length, end = text.length - (after as NSString).length
        guard end >= start, text.substring(to: start) as NSString == before as NSString,
              text.substring(from: end) as NSString == after as NSString else { return nil }
        return NSRange(location: start - 1, length: end - start + 1)
    }
}

extension AnnotatorToolbar {
    var canSearchFromMessage: Bool {
        model.shown && model.offer.offersTarget && model.controls.contains(.message) && !model.sending
            && targetFrame != nil
    }

    var searchableSessions: SessionMenu.Menu {
        SessionMenu.menu(model.listing.sessions, destination: model.offer.destination, targetNotFirst: true)
    }

    /// Nil while the field submits, when it has let go of its text view.
    var messageText: NSTextView? { panel.firstResponder as? NSTextView }

    /// The message with a word being composed, which `Model.message` does not have yet.
    var message: String { messageText?.string ?? model.message }

    /// An `@` was typed at `place`, where a word would start: the sessions it can name are listed under
    /// the target, and the field keeps the keyboard.
    func searchSessions(fromAt place: Int) {
        closeSearch()
        guard canSearchFromMessage, let text = messageText,
              let at = AtSearch(typedAt: place, in: text.string, image: model.imageNumber, menu: searchableSessions,
                              target: model.offer.destination?.id) else { return }
        model.typedAt = true
        if searchObservers.isEmpty {
            searchObservers = [NSText.didChangeNotification, NSTextView.didChangeSelectionNotification].map { name in
                NotificationCenter.default.addObserver(forName: name, object: text, queue: nil) { [weak self] _ in
                    MainActor.assumeIsolated { self?.readSearch(edited: name == NSText.didChangeNotification) }
                }
            }
        }
        openSearch(at, in: text)
    }

    private func openSearch(_ at: AtSearch, in text: NSTextView) {
        atSearch = at
        publishSearching()
        typingAsTyped = TypingAsTyped(in: text)
        targetShade?.show(open: true)
        showMatches()
    }

    /// A turn later: SwiftUI may be putting the message in the text view, which closes a search too.
    private func publishSearching() {
        DispatchQueue.main.async { [weak self] in
            guard let self, model.searching != (atSearch != nil) else { return }
            model.searching = atSearch != nil
        }
    }

    /// Reads the search's words from the message as it is now, and lists what they find. The list
    /// closes once they are no longer a search, and opens again when an edit makes them one. Words that
    /// name a session pick it (`pickNamedSession`). `edited`: the words changed, not the caret alone.
    func readSearch(edited: Bool = false) {
        guard atSearch != nil || !closedSearches.isEmpty else { return }
        guard canSearchFromMessage else { return endSearch() }
        guard message.count <= Model.messageLimit else {
            // The field cuts the message to its limit first.
            return DispatchQueue.main.async { [weak self] in self?.readSearch() }
        }
        lazy var menu = searchableSessions
        guard var at = atSearch else {
            guard let text = messageText else { return }
            let naming = (edited ? searchNamingASession : nil) ?? (pendingSession == nil ? nil : namePending)
            if let naming { return pickSoon(namedAfter: naming) }
            let selection = text.selectedRange()
            for index in closedSearches.indices.reversed() {
                var closed = closedSearches[index]
                guard closed.image == model.imageNumber, closed.holds(selection, in: text.string),
                      let words = closed.words(in: text.string), !AtSearch.ends(words, in: menu) else { continue }
                closed.matches.search(words, in: menu)
                guard !closed.matches.rows.isEmpty else { continue }
                closedSearches.removeSubrange(index...)
                return openSearch(closed, in: text)
            }
            return
        }
        guard model.imageNumber == at.image else { return endSearch() }
        if at.namedSession(in: message, menu: menu) != nil { return pickSoon(namedAfter: at) }
        guard let words = at.words(in: message), !AtSearch.ends(words, in: menu) else { return closeSearch() }
        if !caretIsIn(at) {
            // A turn later: the field moves its selection as it submits, before it asks to send.
            DispatchQueue.main.async { [weak self] in self?.closeSearchTheCaretLeft() }
        }
        guard words != at.matches.query else { return }
        at.matches.search(words, in: menu)
        atSearch = at
        showMatches()
    }

    private func closeSearchTheCaretLeft() {
        if let at = atSearch, !caretIsIn(at), !settle(at) { closeSearch() }
    }

    private func caretIsIn(_ at: AtSearch) -> Bool {
        messageText.map { at.holds($0.selectedRange(), in: $0.string) } ?? false
    }

    /// The sessions on offer changed, or the image they are for.
    func sessionsChanged() {
        if var at = atSearch {
            guard canSearchFromMessage, model.imageNumber == at.image else { return endSearch() }
            at.matches.sessionsChanged(to: searchableSessions)
            atSearch = at
            showMatches()
        }
        if let naming = searchNamingASession { pickSoon(namedAfter: naming) }
    }

    /// The list closes, and the `@` and its words stay in the message. An edit there may open it again
    /// when it is remembered.
    func closeSearch(remembering: Bool = true) {
        guard let at = atSearch else { return }
        if remembering { closedSearches.append(at) }
        atSearch = nil
        publishSearching()
        typingAsTyped?.restore()
        typingAsTyped = nil
        targetShade?.show(open: false)
        sessionList.close()
    }

    /// The list closes for good: the `@` and its words are plain words from here on.
    func endSearch() {
        closeSearch()
        closedSearches = []
        namePending = nil
        searchObservers.forEach(NotificationCenter.default.removeObserver)
        searchObservers = []
    }

    /// A key in the message field while the sessions are listed. True when it was taken. The rest go to
    /// the field, whose changes the search follows.
    func searchKeyDown(_ event: NSEvent) -> Bool {
        let key = EditorCore.Key(keyCode: event.keyCode, characters: nil)
        if repeatsKeyThatClosedList(event) { return true }
        if event.isARepeat, event.characters == "@", atSearch?.isAlone == true { return true }
        if key != .escape { pickNamedSession() }
        guard atSearch != nil, event.modifierFlags.isDisjoint(with: [.control, .option, .command]) else { return false }
        let shift = event.modifierFlags.contains(.shift)
        guard !shift || key == .returnKey else { return false }
        closeSearchTheCaretLeft()
        readSearch()
        guard atSearch != nil else { return false }
        switch key {
        case .returnKey?: returnInMessage()
        case .tab?:
            if atSearch?.isAlone == true {
                keepTarget()
            } else if pickNamedSession(atOnce: true) ?? pickHighlighted() == nil {
                NSSound.beep()
            }
        case .escape?: cancelSearch()
        case .up?: moveHighlight(by: -1)
        case .down?: moveHighlight(by: 1)
        default: return false
        }
        if atSearch == nil { keyThatClosedList = key }
        return true
    }

    private func moveHighlight(by step: Int) {
        atSearch?.matches.moveHighlight(by: step)
        showMatches()
    }

    /// Cmd+Return, a press on Send, or Return with no list open. While the sessions are listed, the highlighted one is
    /// picked first, and with none highlighted nothing is sent: the message names a session that was
    /// not found, so it must not go to the one set before. An `@` alone names none: it goes, and the
    /// message is sent to the session on the bar.
    func sendFromMessage() {
        if keysForMessage != nil {
            keysForMessage?.thenSends = true
            return
        }
        readSearch()
        if pendingSession != nil {
            guard let picked = pickNamedSession(atOnce: true), model.offer.destination?.id == picked.id else { return NSSound.beep() }
            return send()
        }
        guard let at = atSearch else { return send() }
        if at.isAlone {
            leaveSearch()
            return send()
        }
        if pickListed() { send() }
    }

    /// Picks the highlighted session. With none highlighted it beeps, and the list stays open.
    @discardableResult
    func pickListed() -> Bool {
        guard let at = atSearch else { return false }
        if let picked = pickHighlighted(), model.offer.destination?.id == picked.id { return true }
        NSSound.beep()
        DispatchQueue.main.async { [weak self] in self?.returnCaret(to: at) }
        return false
    }

    /// The field selected its words as it submitted, and nothing was sent: the caret goes back to the
    /// search's, with the list still open.
    private func returnCaret(to at: AtSearch) {
        guard canSearchFromMessage, model.imageNumber == at.image, let text = messageText, let range = at.range(in: text.string) else { return }
        if !caretIsIn(at) { text.putCaret(at: NSMaxRange(range)) }
        if atSearch == nil { openSearch(at, in: text) }
    }

    /// Picks the highlighted session, takes the `@` and its words out of the message, and leaves the
    /// caret where they were. Words typed after a whole title are the message's, and stay.
    @discardableResult
    private func pickHighlighted() -> AgentDestination? {
        guard let at = atSearch, let row = at.highlightedRow else { return nil }
        let named = at.namedSession(in: message, menu: searchableSessions)?.taken
        let menuLine = TargetMenuActions.menuLine(top: searchableSessions.topRows.map(\.destination), list: "at",
                                                  rows: at.matches.rows.map(\.destination), picked: row.destination)
        endSearch()
        messageText?.unmarkText()
        guard let range = named ?? at.range(in: message), takeOut(range) else { return nil }
        choose(row.destination, menuLine: menuLine, caretAt: messageText?.selectedRange().location ?? range.location)
        return row.destination
    }

    /// A row of the list was clicked.
    func pickClicked(_ row: Int) {
        guard atSearch?.matches.rows.indices.contains(row) == true else { return }
        atSearch?.matches.highlight(row)
        pickHighlighted()
    }

    private func showMatches() {
        guard let at = atSearch, let place = listPlace else { return }
        sessionList.show(at.matches.groups, highlighted: at.matches.highlighted, target: model.offer.destination?.id, from: place, over: panel)
    }

    /// The target moved, or the message field's box grew: the list goes with them.
    func placeList() {
        guard atSearch != nil, let place = listPlace else { return }
        sessionList.move(to: place)
    }

    private var listPlace: SessionList.Place? {
        guard let frame = targetFrame else { return nil }
        let local = barView.isFlipped ? frame : CGRect(x: frame.minX, y: barView.bounds.height - frame.maxY, width: frame.width, height: frame.height)
        let target = panel.convertToScreen(barView.convert(local, to: nil))
        let screen = NSScreen.screens.first { $0.frame.contains(NSPoint(x: target.midX, y: target.midY)) } ?? NSScreen.main
        return SessionList.Place(target: target, boxBelow: max(0, fieldHeight - target.height), visible: screen?.visibleFrame ?? .infinite)
    }
}

/// The text view's replacements and predictions, off while the words typed in it are a search: a
/// completion shown ahead of the caret would count as typed. `Model.searching` turns off its spelling
/// correction, which SwiftUI sets again after each letter.
@MainActor
struct TypingAsTyped {
    private weak var text: NSTextView?
    private let replaces: Bool
    private let predicts: NSTextInputTraitType

    init(in text: NSTextView) {
        self.text = text
        replaces = text.isAutomaticTextReplacementEnabled
        predicts = text.inlinePredictionType
        text.isAutomaticTextReplacementEnabled = false
        text.inlinePredictionType = .no
    }

    func restore() {
        text?.isAutomaticTextReplacementEnabled = replaces
        text?.inlinePredictionType = predicts
    }
}
