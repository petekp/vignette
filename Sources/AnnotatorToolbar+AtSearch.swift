import AppKit

/// An `@` typed where a word would start in the message field, which opens the target's menu to
/// search for a session (`docs/rules/session-menu.md`).
struct AtSearch: Equatable {
    /// Where the `@` is in the message, in UTF-16 units, as the field's text view counts.
    let place: Int
    /// The image whose message it is in (`Model.imageNumber`).
    let image: Int
    /// A row was picked. The pick is applied a turn later, and takes the `@` out then.
    var picked = false

    enum End: Equatable {
        /// The `@` leaves the message: a pick, or Backspace in the empty search.
        case removed
        /// The `@` stays, and the search's words follow it.
        case kept(words: String)
    }

    /// A change to the message, and where the caret goes after it.
    struct Edit: Equatable {
        let range: NSRange
        let words: String
        let caret: Int
    }

    /// Whether a word would start at `place`: the message's start, or after a space or a line break.
    static func canStart(in message: String, at place: Int) -> Bool {
        guard place > 0 else { return true }
        let text = message as NSString
        guard place <= text.length, let before = UnicodeScalar(text.character(at: place - 1)) else { return false }
        return CharacterSet.whitespacesAndNewlines.contains(before)
    }

    /// Whether `query` ends the search: a space was typed and no session matches, so the words are
    /// the message's.
    static func ends(_ query: String, in menu: SessionMenu.Menu) -> Bool {
        query.last?.isWhitespace == true && SessionMenu.matching(query, in: menu).isEmpty
    }

    /// What `end` does to `message`, or nil when the `@` is no longer in its place.
    func edit(_ end: End, in message: String) -> Edit? {
        let text = message as NSString
        guard place < text.length, text.substring(with: NSRange(location: place, length: 1)) == "@" else { return nil }
        switch end {
        case .removed: return Edit(range: NSRange(location: place, length: 1), words: "", caret: place)
        case .kept(let words):
            return Edit(range: NSRange(location: place + 1, length: 0), words: words, caret: place + 1 + (words as NSString).length)
        }
    }
}

extension AnnotatorToolbar {
    /// A message past its limit is about to be cut, and the `@` with it.
    private var canSearchFromMessage: Bool {
        model.shown && model.offer.offersTarget && !model.sending && targetFrame != nil && model.message.count <= Model.messageLimit
    }

    /// An `@` was typed at `place`, where a word would start: the target's menu opens a turn later,
    /// with the keys typed since in its search. The turn is the run loop's: while a block of the main
    /// queue runs, no other does, and the search field takes the keyboard in one.
    func searchSessions(fromAt place: Int) {
        guard canSearchFromMessage else { return }
        atSearch = AtSearch(place: place, image: model.imageNumber)
        panel.holdKeys()
        RunLoop.main.perform(inModes: [.default]) { [weak self] in
            MainActor.assumeIsolated { self?.openAtSearch() }
        }
    }

    private func openAtSearch() {
        guard let at = atSearch, !at.picked else { return }
        let keys = panel.takeHeldKeys() + queuedKeys()
        guard isOpen(at) else { return settleAtSearch() }
        guard canSearchFromMessage, at.edit(.removed, in: model.message) != nil else {
            return settleAtSearch(typing: Self.withoutReturn(keys))
        }
        let chosen = showTargetMenu(fromKeys: true, fromAt: true, typed: keys)
        // A pick ends the search itself, a turn later (`takeTargetMenuPicks`).
        guard !chosen, atSearch?.picked == false, let search = targetMenuActions.open?.search else { return }
        let next = Self.withoutReturn(search.earlyKeys) + queuedKeys()
        if isOpen(at) {
            let caret = end(at, search.removesAt ? .removed : .kept(words: search.query))
            // Another app that came forward and closed the menu keeps the keyboard.
            if fieldPanel.isKeyWindow || NSApp.isActive { typeInMessage(caretAt: caret ?? .max) }
            settleAtSearch(typing: next)
        } else {
            settleAtSearch()
        }
    }

    private func isOpen(_ at: AtSearch) -> Bool { model.shown && model.imageNumber == at.image }

    /// The `@` has left the message or stays in it as a plain character. A field that did not get the
    /// keys back has lost them only now (`observeKeys`). `keys`, typed before the field had them, go
    /// to it last, since an `@` among them starts another search.
    func settleAtSearch(typing keys: [NSEvent] = []) {
        atSearch = nil
        guard fieldPanel.isKeyWindow else { return messageLostKeys() }
        if model.controls.contains(.message) { fieldPanel.type(keys) }
    }

    /// The keys typed that no window has had yet, but for a Down, which may be the one that highlights
    /// the menu's first row. A menu takes them before its search field has the keyboard, and those
    /// posted to a menu that has closed reach nothing.
    func queuedKeys() -> [NSEvent] {
        var keys: [NSEvent] = []
        while let key = NSApp.nextEvent(matching: .keyDown, until: nil, inMode: .default, dequeue: true) { keys.append(key) }
        return keys.filter { EditorCore.Key(keyCode: $0.keyCode, characters: nil) != .down }
    }

    /// A Return typed to pick a session must not send the message when the search never had it.
    private static func withoutReturn(_ keys: [NSEvent]) -> [NSEvent] {
        keys.filter { EditorCore.Key(keyCode: $0.keyCode, characters: nil) != .returnKey }
    }

    /// Makes `end`'s change to the message, and returns where the caret goes. Through the field's text
    /// view while it has the keys: a change to the model alone puts the caret after the last word.
    func end(_ at: AtSearch, _ end: AtSearch.End) -> Int? {
        let text = fieldPanel.isKeyWindow ? fieldPanel.firstResponder as? NSTextView : nil
        guard let edit = at.edit(end, in: text?.string ?? model.message) else { return nil }
        if let text {
            guard text.shouldChangeText(in: edit.range, replacementString: edit.words) else { return nil }
            text.textStorage?.replaceCharacters(in: edit.range, with: edit.words)
            text.didChangeText()
        } else {
            model.message = (model.message as NSString).replacingCharacters(in: edit.range, with: edit.words)
        }
        return edit.caret
    }
}
