import AppKit

/// A Return pressed after an `@` and a session's name, before the sessions were listed, and the keys pressed
/// after it (`docs/live-ink-note.md`). It waits only while the `@`'s list is open.
struct WaitingReturn {
    let command: Bool
    /// The `@` and its words. The keys after it type at their end, or in their place once they pick.
    let range: NSRange
    /// The row highlighted when Return was pressed.
    let row: SessionMenu.Row.ID?
    /// A row was highlighted then, or had been until its session closed.
    let sawRow: Bool
    let monitor: Any?
    var keys: [NSEvent] = []

    /// The letters and spaces among the keys, less those a Delete took back.
    var words: String {
        let typed = keys.filter { $0.modifierFlags.isDisjoint(with: [.command, .control, .function]) }.compactMap(\.characters).joined()
        return typed.reduce(into: "") { words, letter in
            if letter == "\u{7F}" { _ = words.popLast() } else if letter.asciiValue.map({ $0 >= 32 }) ?? true { words.append(letter) }
        }
    }
}

extension LiveNotePopover {
    private var allListed: Bool { choice.candidates?.complete == true }
    var sessionsAreComing: Bool { !allListed && !gaveUpOnSessions }

    /// Return, or ⌘Return with `command`, while a session still to be listed may be the one the words are for: it
    /// waits for the sessions, and so do the keys after it. False when it has nothing to wait for.
    func returnWaits(command: Bool) -> Bool {
        search.read()
        guard sessionsAreComing, waitingReturn == nil, let at = search.open, !at.isAlone, !at.arrowChoseRow,
              let range = messageText.flatMap({ at.range(in: $0.string) }) else { return false }
        let monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] key in
            MainActor.assumeIsolated { self.map { key.window === $0.content.window && $0.waitsBehindReturn(key) } ?? false } ? nil : key
        }
        waitingReturn = WaitingReturn(command: command, range: range, row: at.highlightedRow?.id,
                                      sawRow: at.highlightedRow != nil || at.matches.highlightedClosed, monitor: monitor)
        perform(#selector(giveUpOnSessions), with: nil, afterDelay: AnnotatorToolbar.keysForMessageWait, inModes: [.common])
        return true
    }

    @objc private func giveUpOnSessions() { finishWaitingReturn() }

    /// Whether `key` waits behind a Return that does. Esc or ⌘W takes the `@` back with everything typed after it. Up and Down
    /// move the highlight, and right after the Return they take it back, so the next one picks and does not send.
    func waitsBehindReturn(_ key: NSEvent) -> Bool {
        guard let waiting = waitingReturn, key.type == .keyDown else { return false }
        let isListKey = [53, 125, 126].contains(key.keyCode) && key.modifierFlags.isDisjoint(with: [.command, .option, .control, .shift])
        if isListKey || key.isCommandW {
            if waiting.keys.isEmpty, search.open?.matches.rows.isEmpty == false { endWaitingReturn() }
            return false
        }
        waitingReturn?.keys.append(key)
        return true
    }

    /// Every session is listed.
    func answerWaitingReturn() {
        finishWaitingReturn()
        search.closeIfASpaceEndedIt()
    }

    /// Return picks the session its words find, and the keys after it follow. With none found it beeps, and no Return or
    /// Tab among those keys counts: they were typed for a session that was not picked.
    private func finishWaitingReturn() {
        guard let waiting = endWaitingReturn() else { return }
        let finds = findsSession(for: waiting)
        if finds { returnNow(command: waiting.command) } else { NSSound.beep() }
        if !allListed {
            gaveUpOnSessions = true
            search.sessionsChanged()
        }
        if !finds { search.closeIfASpaceEndedIt() }
        for key in waiting.keys where !sent && !closing && (finds || ![36, 48, 76].contains(key.keyCode)) { take(key) }
    }

    /// Whether Return now picks a session the person saw or named. A row that was not highlighted at Return counts only
    /// once every session is listed, and in place of one that was, only when the words are its title.
    private func findsSession(for waiting: WaitingReturn) -> Bool {
        search.read()
        let choseRow = search.open?.arrowChoseRow == true
        if search.namesSession { return !waiting.sawRow && !choseRow }
        let isNamed = search.open?.sessionNamedInFull != nil
        let seenRowClosed = waiting.sawRow && search.open?.matches.highlightedClosed == true
        if allListed, !choseRow, !(waiting.sawRow && isNamed), !seenRowClosed { search.searchAgain() }
        guard let row = search.open?.highlightedRow else { return false }
        return choseRow || row.id == waiting.row || (allListed && (!waiting.sawRow || isNamed))
    }

    /// The row highlighted when Return was pressed is picked, if it still is, and the letters after it are kept.
    func searchIsLeft() {
        guard canSearchFromMessage, let waiting = waitingReturn, let row = waiting.row, search.open?.highlightedRow?.id == row else { return }
        endWaitingReturn()
        guard search.takeReturn(), search.open == nil, !waiting.words.isEmpty else { return }
        messageText?.insertText(waiting.words, replacementRange: NSRange(location: waiting.range.location, length: 0))
    }

    /// The `@`'s list closed while a Return waited, as when another app takes the keys: the comment keeps the words
    /// typed after it, and nothing is sent.
    func keepWordsAfterWaitingReturn() {
        guard let waiting = endWaitingReturn(), !waiting.words.isEmpty, let text = messageText else { return }
        text.insertText(" " + waiting.words, replacementRange: NSRange(location: NSMaxRange(waiting.range), length: 0))
    }

    @discardableResult
    private func endWaitingReturn() -> WaitingReturn? {
        defer { waitingReturn = nil }
        waitingReturn?.monitor.map(NSEvent.removeMonitor)
        NSObject.cancelPreviousPerformRequests(withTarget: self, selector: #selector(giveUpOnSessions), object: nil)
        return waitingReturn
    }
}
