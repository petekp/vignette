import AppKit

extension AtSearch {
    /// A session that a message names after the `@` by its whole title, with words of the message after it.
    struct NamedSession {
        let row: SessionMenu.Row
        /// The `@` and the title, in the message.
        let title: NSRange
        /// What a pick takes out: the `@`, the title and the space after it.
        let taken: NSRange
    }

    /// The session `message` names, or nil while the words may still become a longer title. Of the
    /// sessions with that title it is the one an arrow chose, else the highlighted one, else the one
    /// Return picks for the title alone.
    func namedSession(in message: String, menu: SessionMenu.Menu) -> NamedSession? {
        guard let words = words(in: message), let range = range(in: message),
              let title = SessionMenu.leadingTitle(of: words, in: menu) else { return nil }
        let seen = [matches.arrowRow, highlightedRow].lazy.compactMap { row in title.rows.first { $0.id == row?.id } }.first
        let rest = words[title.end...]
        let messageGoesOn = rest.contains { !$0.isWhitespace } && !title.mayGoOn
        guard messageGoesOn || rest.contains(where: \.isNewline), let row = seen ?? title.rows.first,
              let parting = rest.first else { return nil }
        let titled = (("@" + words[..<title.end]) as NSString).length
        let keepsParting = parting.isNewline && range.location > 0
        let partingLength = keepsParting ? 0 : (String(parting) as NSString).length
        return NamedSession(row: row, title: NSRange(location: range.location, length: titled),
                            taken: NSRange(location: range.location, length: titled + partingLength))
    }
}

extension AnnotatorToolbar {
    /// The open `@`, or one whose list closed and whose words hold the caret, when a session is named after it.
    var searchNamingASession: AtSearch? {
        guard canSearchFromMessage else { return nil }
        lazy var menu = searchableSessions
        if let at = atSearch { return at.namedSession(in: message, menu: menu) == nil ? nil : at }
        guard let text = messageText else { return nil }
        return closedSearches.last {
            $0.image == model.imageNumber && $0.holds(text.selectedRange(), in: text.string)
                && $0.namedSession(in: text.string, menu: menu) != nil
        }
    }

    /// A turn later, or at the next key: the text view may be part way through an insertion.
    func pickSoon(namedAfter at: AtSearch) {
        namePending = at
        DispatchQueue.main.async { [weak self] in self?.pickNamedSession() }
    }

    /// The session a waiting pick is for, as the message is now.
    var pendingSession: AtSearch.NamedSession? {
        guard canSearchFromMessage, let at = namePending, at.image == model.imageNumber else { return nil }
        return at.namedSession(in: message, menu: searchableSessions)
    }

    /// Picks the session the message names, and takes the `@` and its title out from behind the caret,
    /// which stays among the letters it was among. Undo brings the words back, as plain words. The pick
    /// waits for a word being composed to end, and for the caret to leave the title, which may still be
    /// under correction. `atOnce`: the message is being sent, or Tab was pressed.
    @discardableResult
    func pickNamedSession(atOnce: Bool = false) -> AgentDestination? {
        guard let named = pendingSession else {
            namePending = nil
            return nil
        }
        guard atOnce || fieldIsPast(named.title) else { return nil }
        let destination = named.row.destination
        let menuLine = TargetMenuActions.menuLine(top: searchableSessions.topRows.map(\.destination), list: "at",
                                                  rows: [destination], picked: destination)
        endSearch()
        messageText?.unmarkText()
        onMessageTypingEnded?()
        guard takeOut(named.taken) else { return nil }
        choose(destination, menuLine: menuLine, caretAt: nil)
        return destination
    }

    private func fieldIsPast(_ title: NSRange) -> Bool {
        guard let text = messageText else { return true }
        let caret = text.selectedRange().location
        let caretIsInTitle = caret > title.location && caret <= NSMaxRange(title)
        // An undo's words reach the text view later than the model.
        return !text.hasMarkedText() && text.string == model.message && !caretIsInTitle
    }

    /// Takes `range` out of the message. The caret stays among the letters it was among.
    func takeOut(_ range: NSRange) -> Bool {
        let rest = (message as NSString).replacingCharacters(in: range, with: "")
        if let text = messageText {
            guard text.shouldChangeText(in: range, replacementString: "") else { return false }
            let selection = text.selectedRange()
            func moved(_ place: Int) -> Int { place - min(max(place - range.location, 0), range.length) }
            let start = moved(selection.location)
            text.textStorage?.replaceCharacters(in: range, with: "")
            text.setSelectedRange(NSRange(location: start, length: moved(NSMaxRange(selection)) - start))
            text.didChangeText()
        }
        if model.message != rest { model.message = rest }
        return true
    }
}
