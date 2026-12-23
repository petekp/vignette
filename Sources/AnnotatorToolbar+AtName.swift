import AppKit

extension AtSearch {
    /// The session that `message` names after the `@` by its whole title, with words of the message
    /// typed after it, and the range a pick takes out: the `@`, the title and the space after it. Nil
    /// while the words may still become a longer title. Of the sessions with that title it is the one
    /// an arrow chose, else the one Return picks for the title alone.
    func namedSession(in message: String, menu: SessionMenu.Menu) -> (row: SessionMenu.Row, range: NSRange)? {
        guard let words = words(in: message), let range = range(in: message),
              let title = SessionMenu.leadingTitle(of: words, in: menu),
              let row = title.rows.first(where: { $0.id == arrowRow?.id }) ?? title.rows.first else { return nil }
        let rest = words[title.end...]
        let messageGoesOn = rest.contains { !$0.isWhitespace } && !title.mayGoOn
        guard messageGoesOn || rest.contains(where: \.isNewline), let parting = rest.first else { return nil }
        let keepsParting = parting.isNewline && range.location > 0
        let taken = "@" + words[..<title.end] + (keepsParting ? "" : String(parting))
        return (row, NSRange(location: range.location, length: (taken as NSString).length))
    }
}

extension AnnotatorToolbar {
    /// The session named after the open `@`, or after one whose list closed and whose words hold the caret.
    var sessionNamedAtCaret: (row: SessionMenu.Row, range: NSRange)? {
        guard canSearchFromMessage else { return nil }
        let menu = searchableSessions
        if let at = atSearch { return at.namedSession(in: message, menu: menu) }
        guard let text = messageText else { return nil }
        return closedSearches.reversed().lazy
            .filter { $0.image == self.model.imageNumber && $0.holds(text.selectedRange(), in: text.string) }
            .compactMap { $0.namedSession(in: text.string, menu: menu) }.first
    }

    /// A turn later, or at the next key: the text view may be part way through an insertion.
    func pickNamedSessionSoon() {
        namePending = true
        DispatchQueue.main.async { [weak self] in self?.pickNamedSession() }
    }

    /// Picks the session the message names, and takes the `@` and its title out from behind the caret,
    /// which stays among the letters it was among. Undo brings the words back, as plain words.
    /// A word being composed waits for its end, unless `composing`: the message is being sent as it is.
    @discardableResult
    func pickNamedSession(composing: Bool = false) -> AgentDestination? {
        guard namePending else { return nil }
        namePending = false
        // An undo's words reach the text view later than the model.
        let fieldIsSettled = messageText.map { !$0.hasMarkedText() && $0.string == model.message } ?? true
        guard composing || fieldIsSettled, let (row, range) = sessionNamedAtCaret else { return nil }
        let menuLine = TargetMenuActions.menuLine(top: searchableSessions.topRows.map(\.destination), list: "at",
                                                  rows: [row.destination], picked: row.destination)
        endSearch()
        messageText?.unmarkText()
        onMessageTypingEnded?()
        guard takeOut(range) else { return nil }
        choose(row.destination, menuLine: menuLine, caretAt: nil)
        return row.destination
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
