import AppKit

/// The `@` in the message field, which picks the session on the bar (`FieldAtSearch`).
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

    /// Nil while the field submits, when it has let go of its text view.
    var messageText: NSTextView? { panel.firstResponder as? NSTextView }

    var storedMessage: String {
        get { model.message }
        set { model.message = newValue }
    }

    var messageNumber: Int { model.imageNumber }
    var messageLimit: Int? { Model.messageLimit }
    var targetRowID: String? { model.offer.destination?.id }

    /// The message with a word being composed, which `Model.message` does not have yet.
    var message: String { search.message }

    /// An `@` was typed at `place`, where a word would start.
    func searchSessions(fromAt place: Int) {
        if search.start(at: place) { model.typedAt = true }
    }

    func searchChanged(isOpen: Bool) {
        // A turn later: SwiftUI may be putting the message in the text view, which closes a search too.
        DispatchQueue.main.async { [weak self] in
            guard let self, model.searching != (atSearch != nil) else { return }
            model.searching = atSearch != nil
        }
        targetShade?.show(open: isOpen)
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

    /// The card closes, or the keys leave the field.
    func leaveSearch() { search.leave() }

    /// The field lost the keys. A session the `@` names in full is picked once the picture has them,
    /// a turn later. When they went to another app the card may be closing, and it keeps no pick, so
    /// the title stays in the message.
    func fieldLostKeys() {
        let at = atSearch
        leaveSearch()
        guard let at else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self, model.shown, atSearch == nil, editorHasKeys?() == true else { return }
            search.settle(at)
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
