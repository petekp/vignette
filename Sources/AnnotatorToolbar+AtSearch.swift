import AppKit

/// The `@` typed in the message field, which picks the session on the bar (`FieldAtSearch`). The letters
/// after it are typed in the session control (`SearchField`).
extension AnnotatorToolbar: AtSearchHost {
    /// The `@` in the message whose sessions are listed, while they are.
    var atSearch: AtSearch? { search.open }

    var canSearchFromMessage: Bool {
        model.shown && model.offer.offersTarget && model.controls.contains(.message) && !model.sending
            && targetFrame != nil
    }

    var searchableSessions: SearchableSessions {
        SearchableSessions(sessions: model.listing.sessions, target: model.offer.destination, targetNotFirst: true)
    }

    /// The field comes with the session list, so nothing waits for more.
    var sessionsAreComing: Bool { false }

    /// Nil while the message field submits, when it has let go of its text view.
    var messageText: NSTextView? { searchField.origin == nil ? panel.firstResponder as? NSTextView : searchField.text }

    var lettersStart: Int? { searchField.origin.map { $0.place + 1 } }

    var storedMessage: String {
        get { model.message }
        set { model.message = newValue }
    }

    var messageNumber: Int { model.imageNumber }
    /// The letters of a search are not in the message, so nothing cuts them.
    var messageLimit: Int? { searchField.origin == nil ? Model.messageLimit : nil }
    var targetRowID: String? { model.offer.destination?.id }

    /// The message with a word being composed, which `Model.message` does not have yet.
    var message: String { search.message }

    /// An `@` was typed at `place`, where a word would start.
    func searchSessions(fromAt place: Int) {
        guard let start = lettersStart else { return startSearch(at: place) }
        // Among a search's letters, after a space: they are the message's words, and this `@` starts another search.
        guard place > 0 else { return }
        search.end()
        startSearch(at: start + place)
    }

    /// Takes the `@` at `place` out of the message, and gives the keys to the session control's field.
    private func startSearch(at place: Int) {
        guard canSearchFromMessage, let message = messageText else { return }
        let typed = NSRange(location: place, length: 1)
        let caret = message.firstRect(forCharacterRange: typed, actualRange: nil)
        messageField = message.delegate as? NSView
        // A message longer than its field shows its first lines while the search has the keys.
        let isScrolled = (message.enclosingClipView?.bounds.minY ?? 0) > 0
        message.insertText("", replacementRange: typed)
        model.searchMark = isScrolled ? nil : messageField.map { $0.convert(panel.convertFromScreen(caret), from: nil) }
        model.searchHasLetters = false
        searchField.open(at: .init(place: place, image: model.imageNumber), target: targetTitle)
        // Before the keys move, so the bar never draws a message field that is not typed in.
        model.searching = true
        panel.makeFirstResponder(searchField.text)
        guard search.start(at: place) else {
            model.searching = false
            return returnLetters()
        }
        model.typedAt = true
        caretTrip.hideCaret(of: searchField.text)
        caretTrip.go(from: caret, to: searchField.text.caretOnScreen, over: barView)
    }

    func searchChanged(isOpen: Bool) {
        targetShade?.show(open: isOpen)
        if isOpen { return }
        let start = searchField.text.caretOnScreen, target = targetRowID, width = targetWidth
        let hadKeys = panel.firstResponder === searchField.text, isQuiet = leavesSearchQuietly
        returnLetters()
        // A turn later the pick is made, and the message field has the focus as SwiftUI sees it.
        DispatchQueue.main.async { [weak self] in
            guard let self, atSearch == nil else { return }
            model.searching = false
            guard hadKeys, !isQuiet, model.shown, let message = messageText else { return caretTrip.end() }
            announce(targetRowID == target ? "Still \(targetTitle)" : "Session: \(targetTitle)")
            // The bar is centred, so half of what the new name adds moves the message field.
            caretTrip.go(from: start, to: message.caretOnScreen.offsetBy(dx: (targetWidth - width) / 2, dy: 0), over: barView)
        }
    }

    /// Puts the `@` and its letters in the message where the `@` was typed. The message field has the keys and the
    /// caret again when the search had them. Another image's message takes none of them.
    private func returnLetters() {
        guard let origin = searchField.origin else { return }
        let text = searchField.text
        text.unmarkText()
        let whole = message, letters = "@" + text.string
        var caret = text.selectedRange()
        let hadKeys = panel.firstResponder === text
        searchField.close()
        if hadKeys { panel.makeFirstResponder(messageField) }
        guard origin.image == model.imageNumber else { return }
        if let message = messageText {
            let place = min(origin.place, (message.string as NSString).length)
            message.insertText(letters, replacementRange: NSRange(location: place, length: 0))
            caret.location += place + 1
            message.setSelectedRange(caret)
            message.scrollRangeToVisible(caret)
            caretTrip.hideCaret(of: message)
        }
        if model.message != whole { model.message = whole }
    }

    private var targetTitle: String { model.offer.destination.map { model.targetRow(for: $0).title } ?? ToolbarView.chooseSession }
    private var targetWidth: CGFloat { ToolbarView.targetWidth(nameWidth: ToolbarView.targetNameWidth(targetTitle)) }

    private func announce(_ words: String) {
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested,
                             userInfo: [.announcement: words, .priority: NSAccessibilityPriorityLevel.high.rawValue])
    }

    /// A command in the search's own field. An arrow past the letters leaves the search.
    func searchCommand(_ command: Selector) -> Bool {
        let text = searchField.text, caret = text.selectedRange()
        let isAtStart = caret == NSRange(location: 0, length: 0)
        let isAtEnd = caret == NSRange(location: (text.string as NSString).length, length: 0)
        let wordsFollow = searchField.origin.map { $0.place < (model.message as NSString).length } ?? false
        switch command {
        case #selector(NSResponder.insertNewline(_:)): returnInMessage()
        case #selector(NSResponder.cancelOperation(_:)): search.cancel()
        case #selector(NSResponder.moveLeft(_:)) where isAtStart, #selector(NSResponder.moveRight(_:)) where isAtEnd && wordsFollow:
            search.leavePickingNamedOrCancel()
        case #selector(NSResponder.deleteBackward(_:)) where isAtStart, #selector(NSResponder.deleteWordBackward(_:)) where isAtStart,
             #selector(NSResponder.deleteToBeginningOfLine(_:)) where isAtStart:
            // It takes the `@`, so the letters after it are the message's words.
            search.end()
            messageText?.deleteBackward(nil)
        default: return false
        }
        return true
    }

    /// The keys went to another view of the bar, as with Control+Tab: the search ends as at a press there.
    func searchFieldResigned() {
        DispatchQueue.main.async { [weak self] in
            guard let self, searchField.origin != nil, panel.firstResponder !== searchField.text else { return }
            search.leavePickingNamedOrCancel()
        }
    }

    /// Undo during a search takes the search back. True when it did.
    func undoSearch() -> Bool {
        guard atSearch != nil else { return false }
        search.cancel(leavesUndoStep: false)
        return true
    }

    func searchIsLeft() {}

    func messageTypingEnded() { onMessageTypingEnded?() }

    func choose(_ row: SessionMenu.Row, from listed: [SessionMenu.Row]?, caretAt place: Int?) {
        guard let destination = row.destination else { return }
        let menuLine = listed.flatMap { rows in
            TargetMenuActions.menuLine(top: searchableSessions.menu.topRows.compactMap(\.destination), list: "at",
                                       rows: rows.compactMap(\.destination), picked: destination)
        }
        choose(destination, menuLine: menuLine, caretAt: place)
    }

    func keepTarget(caretAt place: Int) {
        guard let target = model.offer.destination else { return }
        choose(target, menuLine: nil, caretAt: place)
    }

    /// Cmd+Return, a press on Send, or Return with no list open.
    func sendFromMessage() {
        if keysForMessage != nil {
            keysForMessage?.thenSends = true
            return
        }
        if search.settleBeforeSending() { send() }
    }

    /// Return in the message field. While the sessions are listed it picks one and sends nothing, so
    /// the next Return sends.
    func returnInMessage() {
        if keysForMessage == nil, search.takeReturn() { return }
        sendFromMessage()
    }

    func searchKeyDown(_ event: NSEvent) -> Bool { search.keyDown(event) }

    /// The card closes, or another app takes the keys: nothing is announced, and no caret moves.
    func leaveSearch() {
        leavesSearchQuietly = true
        search.leave()
        leavesSearchQuietly = false
    }

    /// The field lost the keys, which a turn later says where to. A press on the picture leaves the search as an
    /// arrow does. When they went to another app the card may be closing, and it keeps no pick, so the letters go
    /// into the message.
    func fieldLostKeys() {
        guard atSearch != nil else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            if model.shown, editorHasKeys?() == true { search.leavePickingNamedOrCancel() } else { leaveSearch() }
        }
    }

    var listPlace: (place: SessionList.Place, window: NSWindow)? {
        guard let frame = targetFrame else { return nil }
        let local = barView.isFlipped ? frame : CGRect(x: frame.minX, y: barView.bounds.height - frame.maxY, width: frame.width, height: frame.height)
        let target = panel.convertToScreen(barView.convert(local, to: nil))
        let screen = NSScreen.screens.first { $0.frame.contains(NSPoint(x: target.midX, y: target.midY)) } ?? NSScreen.main
        return (SessionList.Place(target: target, boxBelow: max(0, fieldHeight - target.height), visible: screen?.visibleFrame ?? .infinite), panel)
    }
}

private extension NSView {
    var enclosingClipView: NSClipView? { sequence(first: self, next: \.superview).lazy.compactMap { $0 as? NSClipView }.first }
}
