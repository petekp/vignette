import AppKit

// MARK: What an `@` leaves behind when its list closes

extension AnnotatorToolbar {
    /// The person went elsewhere with the list open: the message keeps no `@` alone, a session named
    /// by its whole title is picked, and any other words stay as plain words.
    func leaveSearch() {
        if let at = atSearch, settle(at) { return }
        endSearch()
    }

    /// Takes the `@` out when it is alone or names a session in full, which is picked. The keys stay
    /// where they are. False when its words stay.
    func settle(_ at: AtSearch) -> Bool {
        guard at.image == model.imageNumber, let range = at.range(in: message) else { return false }
        let named = at.sessionNamedInFull
        guard range.length == 1 || named != nil else { return false }
        endSearch()
        if named != nil { onMessageTypingEnded?() }
        guard takeOut(range) else { return true }
        if let named { choose(named.destination, menuLine: nil, caretAt: nil) }
        return true
    }

    /// Esc: the message is as it was before the `@`. Undo brings back the letters typed after it.
    func cancelSearch() {
        guard let at = atSearch else { return }
        endSearch()
        messageText?.unmarkText()
        guard let range = at.range(in: message) else { return }
        if range.length > 1 { onMessageTypingEnded?() }
        _ = takeOut(range)
    }

    /// Return or Tab after an `@` alone: the session on the bar is the one wanted, and the message
    /// goes on where the `@` was.
    func keepTarget() {
        guard let at = atSearch, let target = model.offer.destination, let range = at.range(in: message) else { return }
        endSearch()
        if takeOut(range) { choose(target, menuLine: nil, caretAt: range.location) }
    }

    /// Return in the message field. After an `@` alone it sends nothing.
    func returnInMessage() {
        if atSearch?.isAlone == true { keepTarget() } else { sendFromMessage() }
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
