import AppKit

/// The ways a search ends without a pick from its list.
extension FieldAtSearch {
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

    /// An arrow past the letters, or a press elsewhere: a session they name in full is picked, and otherwise the
    /// message is as it was before the `@`.
    func leavePickingNamedOrCancel() {
        guard open != nil else { return }
        namePending = searchNamingASession
        if pickNamedSession(atOnce: true) != nil { return }
        if let at = open, !settle(at) { cancel() }
    }

    /// Esc: the message is as it was before the `@`. Undo brings back the letters typed after it, unless this is
    /// itself an Undo.
    func cancel(leavesUndoStep: Bool = true) {
        guard let host, let at = open else { return }
        end()
        host.messageText?.unmarkText()
        guard let range = at.range(in: message) else { return }
        guard range.length > 1, leavesUndoStep else { _ = takeOut(range); return }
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
