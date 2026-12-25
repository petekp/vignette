import AppKit

/// The `@` search of one text field: it reads the words after the `@`, lists the sessions they find while the
/// field keeps the keyboard, and picks one (`docs/rules/session-menu.md`). The annotator's message field and live
/// ink's comment field each have one. It knows its field only as an `AtSearchHost`.
@MainActor
final class FieldAtSearch {
    weak var host: (any AtSearchHost)?
    /// The `@` whose sessions are listed, while they are.
    private(set) var open: AtSearch?
    let list: SessionList
    /// The `@`s of this message whose list closed, which an edit to their words may open again.
    private var closed: [AtSearch] = []
    /// The `@` after which the message names a session, while its pick waits (`pickNamedSession`).
    private var namePending: AtSearch?
    private var isLeaving = false
    /// The Return, Tab or Esc that closed the list, until another key comes.
    var keyThatClosedList: EditorCore.Key?
    /// The message's own changes, while an `@`'s words are read from it.
    private var observers: [NSObjectProtocol] = []
    private var typingAsTyped: TypingAsTyped?
    private var menuAtSearch = MenuAtSearch()

    init(list: SessionList) {
        self.list = list
    }

    /// The message with a word being composed, which `storedMessage` does not have yet.
    var message: String { host.map { $0.messageText?.string ?? $0.storedMessage } ?? "" }

    private func menu(of host: any AtSearchHost) -> SessionMenu.Menu { menuAtSearch.menu(of: host.searchableSessions) }

    /// An `@` was typed at `place`, where a word would start: the sessions it can name are listed, and the field
    /// keeps the keyboard. False when the field cannot search now.
    @discardableResult
    func start(at place: Int) -> Bool {
        close()
        // Built anew, so what the rows say of when a session was last active is as of now.
        menuAtSearch = MenuAtSearch()
        guard let host, host.canSearchFromMessage, let text = host.messageText,
              let at = AtSearch(typedAt: place, in: text.string, messageNumber: host.messageNumber, menu: menu(of: host),
                                target: host.targetRowID) else { return false }
        if observers.isEmpty {
            observers = [NSText.didChangeNotification, NSTextView.didChangeSelectionNotification].map { name in
                NotificationCenter.default.addObserver(forName: name, object: text, queue: nil) { [weak self] _ in
                    MainActor.assumeIsolated { self?.read(edited: name == NSText.didChangeNotification) }
                }
            }
        }
        show(at, in: text)
        return true
    }

    private func show(_ at: AtSearch, in text: NSTextView) {
        open = at
        list.onClick = { [weak self] row in self?.pickClicked(row) }
        typingAsTyped = TypingAsTyped(in: text)
        host?.searchChanged(isOpen: true)
        showMatches()
    }

    /// Reads the search's words from the message as it is now, and lists what they find. The list
    /// closes once they are no longer a search, and opens again when an edit makes them one. Words that
    /// name a session pick it (`pickNamedSession`). `edited`: the words changed, not the caret alone.
    func read(edited: Bool = false) {
        guard open != nil || !closed.isEmpty else { return }
        guard let host, host.canSearchFromMessage else { return end() }
        if let limit = host.messageLimit, message.count > limit {
            // The field cuts the message to its limit first.
            return DispatchQueue.main.async { [weak self] in self?.read() }
        }
        lazy var menu = self.menu(of: host)
        guard var at = open else {
            guard let text = host.messageText else { return }
            let naming = (edited ? searchNamingASession : nil) ?? (pendingSession == nil ? nil : namePending)
            if let naming { return pickSoon(namedAfter: naming) }
            let selection = text.selectedRange()
            for index in closed.indices.reversed() {
                var at = closed[index]
                guard at.messageNumber == host.messageNumber, at.holds(selection, in: text.string),
                      let words = at.words(in: text.string), !AtSearch.ends(words, in: menu, sessionsAreComing: host.sessionsAreComing) else { continue }
                at.matches.search(words, in: menu)
                guard !at.matches.rows.isEmpty else { continue }
                closed.removeSubrange(index...)
                return show(at, in: text)
            }
            return
        }
        guard host.messageNumber == at.messageNumber else { return end() }
        if named(after: at, in: message, menu: menu) != nil { return pickSoon(namedAfter: at) }
        guard let words = at.words(in: message), !AtSearch.ends(words, in: menu, sessionsAreComing: host.sessionsAreComing) else { return close() }
        if !caretIsIn(at) {
            // A turn later: the field moves its selection as it submits, before it asks to send.
            DispatchQueue.main.async { [weak self] in self?.closeIfTheCaretLeft() }
        }
        guard words != at.matches.query else { return }
        at.matches.search(words, in: menu)
        open = at
        showMatches()
    }

    private func closeIfTheCaretLeft() {
        guard let at = open, !caretIsIn(at), !pickAsLeft() else { return }
        if !settle(at) { close() }
    }

    /// The field or the caret leaves words typed while sessions were still coming: what is listed counts.
    private func pickAsLeft() -> Bool {
        guard let host, host.sessionsAreComing || open?.wordsWithEarlyRow != nil else { return false }
        host.searchIsLeft()
        isLeaving = true
        defer { isLeaving = false }
        namePending = searchNamingASession
        return pickNamedSession(atOnce: true) != nil
    }

    private func caretIsIn(_ at: AtSearch) -> Bool {
        host?.messageText.map { at.holds($0.selectedRange(), in: $0.string) } ?? false
    }

    func sessionsChanged() {
        if var at = open {
            guard let host, host.canSearchFromMessage, host.messageNumber == at.messageNumber else { return end() }
            at.matches.sessionsChanged(to: menu(of: host))
            open = at
            showMatches()
        }
        if let naming = searchNamingASession { pickSoon(namedAfter: naming) }
    }

    /// The list closes, and the `@` and its words stay in the message. An edit there may open it again
    /// when it is remembered.
    func close(remembering: Bool = true) {
        guard let at = open else { return }
        if remembering { closed.append(at) }
        open = nil
        typingAsTyped?.restore()
        typingAsTyped = nil
        list.close()
        host?.searchChanged(isOpen: false)
    }

    /// The list closes for good: the `@` and its words are plain words from here on.
    func end() {
        closed = []
        close(remembering: false)
        namePending = nil
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
    }

    private func showMatches() {
        if host?.sessionsAreComing == true { open?.keepEarlyRow() }
        guard let at = open, let hang = host?.listPlace else { return }
        list.show(at.matches.groups, highlighted: at.matches.highlighted, target: host?.targetRowID, from: hang.place, over: hang.window)
    }

    func placeList() {
        guard open != nil, let hang = host?.listPlace else { return }
        list.move(to: hang.place)
    }

    // MARK: Picking

    /// Picks the highlighted session. With none highlighted it beeps, and the list stays open.
    @discardableResult
    private func pickListed() -> Bool {
        guard let at = open else { return false }
        if let picked = pickHighlighted(), host?.targetRowID == picked.id { return true }
        NSSound.beep()
        DispatchQueue.main.async { [weak self] in self?.returnCaret(to: at) }
        return false
    }

    /// The field selected its words as it submitted, and nothing was sent: the caret goes back to the
    /// search's, with the list still open.
    private func returnCaret(to at: AtSearch) {
        guard let host, host.canSearchFromMessage, host.messageNumber == at.messageNumber, let text = host.messageText,
              let range = at.range(in: text.string) else { return }
        if !caretIsIn(at) { text.putCaret(at: NSMaxRange(range)) }
        if open == nil { show(at, in: text) }
    }

    /// Picks the highlighted session, takes the `@` and its words out of the message, and leaves the
    /// caret where they were. Words typed after a whole title are the message's, and stay.
    @discardableResult
    private func pickHighlighted() -> SessionMenu.Row? {
        guard let host, let at = open, let row = at.highlightedRow else { return nil }
        let named = named(after: at, in: message, menu: menu(of: host))?.taken
        let range = named ?? at.range(in: message)
        end()
        host.messageText?.unmarkText()
        guard let range, takeOut(range) else { return nil }
        host.choose(row, from: at.matches.rows, caretAt: host.messageText?.selectedRange().location ?? range.location)
        return row
    }

    func pickClicked(_ row: Int) {
        guard open?.matches.rows.indices.contains(row) == true else { return }
        open?.matches.highlight(row)
        pickHighlighted()
    }

    /// None while sessions are still coming: one may have a longer title.
    private func named(after at: AtSearch, in message: String, menu: SessionMenu.Menu) -> AtSearch.NamedSession? {
        let isUnsettled = host?.sessionsAreComing != false || at.wordsWithEarlyRow.map { $0 == at.words(in: message) } == true
        return isLeaving || !isUnsettled ? at.namedSession(in: message, menu: menu) : nil
    }

    /// The open `@`, or one whose list closed and whose words hold the caret, when a session is named after it.
    private var searchNamingASession: AtSearch? {
        guard let host, host.canSearchFromMessage else { return nil }
        lazy var menu = self.menu(of: host)
        if let at = open { return named(after: at, in: message, menu: menu) == nil ? nil : at }
        guard let text = host.messageText else { return nil }
        return closed.last {
            $0.messageNumber == host.messageNumber && $0.holds(text.selectedRange(), in: text.string)
                && named(after: $0, in: text.string, menu: menu) != nil
        }
    }

    /// A turn later, or at the next key: the text view may be part way through an insertion.
    private func pickSoon(namedAfter at: AtSearch) {
        namePending = at
        DispatchQueue.main.async { [weak self] in self?.pickNamedSession() }
    }

    /// The session a waiting pick is for, as the message is now.
    private var pendingSession: AtSearch.NamedSession? {
        guard let host, host.canSearchFromMessage, let at = namePending, at.messageNumber == host.messageNumber else { return nil }
        return named(after: at, in: message, menu: menu(of: host))
    }

    /// Picks the session the message names, and takes the `@` and its title out from behind the caret,
    /// which stays among the letters it was among. Undo brings the words back, as plain words. The pick
    /// waits for a word being composed to end, and for the caret to leave the title, which may still be
    /// under correction. `atOnce`: the message is being sent, or Tab was pressed.
    @discardableResult
    private func pickNamedSession(atOnce: Bool = false) -> SessionMenu.Row? {
        guard let host, let named = pendingSession else {
            namePending = nil
            return nil
        }
        guard atOnce || fieldIsPast(named.title) else { return nil }
        end()
        host.messageText?.unmarkText()
        host.messageTypingEnded()
        guard takeOut(named.taken) else { return nil }
        host.choose(named.row, from: [named.row], caretAt: nil)
        return named.row
    }

    private func fieldIsPast(_ title: NSRange) -> Bool {
        guard let host, let text = host.messageText else { return true }
        let caret = text.selectedRange().location
        let caretIsInTitle = caret > title.location && caret <= NSMaxRange(title)
        // An undo's words reach the text view later than the stored message.
        return !text.hasMarkedText() && text.string == host.storedMessage && !caretIsInTitle
    }

    /// Takes `range` out of the message. The caret stays among the letters it was among.
    private func takeOut(_ range: NSRange) -> Bool {
        guard let host else { return false }
        let rest = (message as NSString).replacingCharacters(in: range, with: "")
        if let text = host.messageText {
            guard text.shouldChangeText(in: range, replacementString: "") else { return false }
            let selection = text.selectedRange()
            func moved(_ place: Int) -> Int { place - min(max(place - range.location, 0), range.length) }
            let start = moved(selection.location)
            text.textStorage?.replaceCharacters(in: range, with: "")
            text.setSelectedRange(NSRange(location: start, length: moved(NSMaxRange(selection)) - start))
            text.didChangeText()
        }
        if host.storedMessage != rest { host.storedMessage = rest }
        return true
    }

    // MARK: Keys

    /// A key in the field, before the field sees it. True when it was taken. The rest go to the field, whose
    /// changes the search follows.
    func keyDown(_ event: NSEvent) -> Bool {
        let key = EditorCore.Key(keyCode: event.keyCode, characters: nil)
        if repeatsKeyThatClosedList(key, isRepeat: event.isARepeat) || repeatsAtAlone(event) { return true }
        if key != .escape { pickNamedSession() }
        guard open != nil, event.modifierFlags.isDisjoint(with: [.control, .option, .command]) else { return false }
        guard !event.modifierFlags.contains(.shift) || key == .returnKey else { return false }
        return takeListKey(key)
    }

    /// The key a command of the field's stands for, for a field that hears commands and no key downs. True when it was taken.
    func command(_ key: EditorCore.Key, isRepeat: Bool) -> Bool {
        if repeatsKeyThatClosedList(key, isRepeat: isRepeat) { return true }
        if key != .escape { pickNamedSession() }
        return open != nil && takeListKey(key)
    }

    private func takeListKey(_ key: EditorCore.Key?) -> Bool {
        closeIfTheCaretLeft()
        read()
        guard open != nil else { return false }
        switch key {
        case .returnKey?: host?.returnInMessage()
        case .tab?:
            if open?.isAlone == true {
                keepTarget()
            } else if pickNamedSession(atOnce: true) ?? pickHighlighted() == nil {
                NSSound.beep()
            }
        case .escape?: cancel()
        case .up?: moveHighlight(by: -1)
        case .down?: moveHighlight(by: 1)
        default: return false
        }
        if open == nil { keyThatClosedList = key }
        return true
    }

    private func moveHighlight(by step: Int) {
        open?.matches.moveHighlight(by: step)
        showMatches()
    }

    /// Whether `event` repeats the `@` that opened the list, held a moment too long.
    func repeatsAtAlone(_ event: NSEvent) -> Bool {
        event.isARepeat && event.characters == "@" && open?.isAlone == true
    }

    /// The `@` that opened the list is held down, in a field that hears of a key once it has typed: the second
    /// `@` goes.
    func dropRepeatedAt() {
        guard let at = open, at.words(in: message) == "@", let range = at.range(in: message) else { return }
        _ = takeOut(NSRange(location: range.location + 1, length: 1))
    }

    /// Whether this key repeats the Return, Tab or Esc that closed the list, held a moment too long: it
    /// would send, move on or close what the field is in.
    func repeatsKeyThatClosedList(_ key: EditorCore.Key?, isRepeat: Bool) -> Bool {
        if isRepeat, key != nil, key == keyThatClosedList { return true }
        keyThatClosedList = nil
        return false
    }

    var namesSession: Bool { pendingSession != nil }

    func searchAgain() {
        guard let host else { return }
        open?.searchAgain(in: message, menu: menu(of: host))
        showMatches()
    }

    func closeIfASpaceEndedIt() {
        if let host, let at = open, pendingSession == nil, at.wasEndedByASpace(in: message, menu: menu(of: host)) { close() }
    }

    /// Return in the field. True when the list was open and took it: it picks and sends nothing, so the next Return sends.
    func takeReturn() -> Bool {
        read()
        guard pendingSession == nil, let at = open else { return false }
        if at.isAlone { keepTarget() } else { pickListed() }
        return true
    }

    /// The message is about to go. While the sessions are listed, the highlighted one is picked first. False, with
    /// a beep, when none is: the message names a session that was not found, so it must not go to the one set
    /// before. An `@` alone names none: it goes, and the message is sent to the target.
    func settleBeforeSending() -> Bool {
        read()
        if pendingSession != nil {
            if let picked = pickNamedSession(atOnce: true), host?.targetRowID == picked.id { return true }
            NSSound.beep()
            return false
        }
        guard let at = open else { return true }
        guard at.isAlone else { return pickListed() }
        leave()
        return true
    }

    // MARK: Closing

    /// The list closes: the message keeps no `@` alone, and any other words stay.
    func leave() {
        let at = open
        end()
        if let at, at.range(in: message)?.length == 1 { settle(at) }
    }

    /// The list closes and the message stays where it is, with its target: it keeps no `@` alone, and a session
    /// it names in full is picked. Any other words stay.
    func leavePickingNamed() {
        if pickAsLeft() { return }
        if pickNamedSession(atOnce: true) != nil { return }
        let at = open
        end()
        if let at { settle(at) }
    }

    /// Takes the `@` out when it is alone or names a session in full, which is picked. The keys stay
    /// where they are. False when its words stay.
    @discardableResult
    func settle(_ at: AtSearch) -> Bool {
        guard let host, at.messageNumber == host.messageNumber, let range = at.range(in: message) else { return false }
        // Words an input method is composing are not in the search's yet.
        let named = at.words(in: message) == at.matches.query ? at.sessionNamedInFull : nil
        guard range.length == 1 || named != nil else { return false }
        close(remembering: false)
        if named != nil { host.messageTypingEnded() }
        guard takeOut(range) else { return true }
        host.messageTypingEnded()
        if let named { host.choose(named, from: nil, caretAt: nil) }
        return true
    }

    /// Esc: the message is as it was before the `@`. Undo brings back the letters typed after it.
    func cancel() {
        guard let host, let at = open else { return }
        end()
        host.messageText?.unmarkText()
        guard let range = at.range(in: message) else { return }
        guard range.length > 1 else { _ = takeOut(range); return }
        // A step of its own, which Undo takes back without the words typed next.
        host.messageTypingEnded()
        _ = takeOut(range)
        host.messageTypingEnded()
    }

    /// Return or Tab after an `@` alone: the target now is the one wanted, and the message
    /// goes on where the `@` was.
    func keepTarget() {
        guard let host, let at = open, host.targetRowID != nil, let range = at.range(in: message) else { return }
        end()
        if takeOut(range) { host.keepTarget(caretAt: range.location) }
    }
}
