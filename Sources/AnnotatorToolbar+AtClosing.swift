import AppKit

// MARK: What an `@` leaves behind when its list closes

extension AnnotatorToolbar {
    /// The card closes, or the keys leave the field: the message keeps no `@` alone, and any other
    /// words stay.
    func leaveSearch() {
        let at = atSearch
        endSearch()
        if let at, at.range(in: message)?.length == 1 { settle(at) }
    }

    /// The field lost the keys. A session the `@` names in full is picked once the picture has them,
    /// a turn later. When they went to another app the card may be closing, and it keeps no pick, so
    /// the title stays in the message.
    func fieldLostKeys() {
        let at = atSearch
        leaveSearch()
        guard let at else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self, model.shown, atSearch == nil, editorHasKeys?() == true else { return }
            settle(at)
        }
    }

    /// Takes the `@` out when it is alone or names a session in full, which is picked. The keys stay
    /// where they are. False when its words stay.
    @discardableResult
    func settle(_ at: AtSearch) -> Bool {
        guard at.image == model.imageNumber, let range = at.range(in: message) else { return false }
        // Words an input method is composing are not in the search's yet.
        let named = at.words(in: message) == at.matches.query ? at.sessionNamedInFull : nil
        guard range.length == 1 || named != nil else { return false }
        closeSearch(remembering: false)
        if named != nil { onMessageTypingEnded?() }
        guard takeOut(range) else { return true }
        onMessageTypingEnded?()
        if let named { choose(named.destination, menuLine: nil, caretAt: nil) }
        return true
    }

    /// Esc: the message is as it was before the `@`. Undo brings back the letters typed after it.
    func cancelSearch() {
        guard let at = atSearch else { return }
        endSearch()
        messageText?.unmarkText()
        guard let range = at.range(in: message) else { return }
        guard range.length > 1 else { _ = takeOut(range); return }
        // A step of its own, which Undo takes back without the words typed next.
        onMessageTypingEnded?()
        _ = takeOut(range)
        onMessageTypingEnded?()
    }

    /// Return or Tab after an `@` alone: the session on the bar is the one wanted, and the message
    /// goes on where the `@` was.
    func keepTarget() {
        guard let at = atSearch, let target = model.offer.destination, let range = at.range(in: message) else { return }
        endSearch()
        if takeOut(range) { choose(target, menuLine: nil, caretAt: range.location) }
    }

    /// Return in the message field. While the sessions are listed it picks one and sends nothing, so
    /// the next Return sends.
    func returnInMessage() {
        if keysForMessage == nil { readSearch() }
        let listIsOpen = keysForMessage == nil && pendingSession == nil && atSearch != nil
        guard listIsOpen else { return sendFromMessage() }
        if atSearch?.isAlone == true { keepTarget() } else { pickListed() }
    }

    /// Whether `event` repeats the Return, Tab or Esc that closed the list, held a moment too long: it
    /// would send, move on or close the annotator.
    func repeatsKeyThatClosedList(_ event: NSEvent) -> Bool {
        let key = EditorCore.Key(keyCode: event.keyCode, characters: nil)
        if event.isARepeat, key != nil, key == keyThatClosedList { return true }
        keyThatClosedList = nil
        return false
    }
}
