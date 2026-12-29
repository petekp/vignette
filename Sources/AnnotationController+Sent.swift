import AppKit

// MARK: What was sent from the open picture

extension AnnotationController {
    /// What the app knows of a picture's sends (`ScreenshotRequests+Sent`).
    struct Sends {
        /// Asked as a picture opens, so its room is kept before its words are read.
        var has: (ScreenshotKey) -> Bool = { _ in false }
        /// Newest first.
        var messages: (ScreenshotKey) -> [SentMessage] = { _ in [] }
        /// Whether these words of the message field went with the last send, and so leave the field.
        var settle: (ScreenshotKey, _ words: String) -> Bool = { _, _ in false }
        /// The emptied field is stored, so the sends can be too.
        var keepSettled: () -> Void = {}
    }

    func titleContent(of shot: Screenshot) -> AgentTitleView.Content? {
        .of(shot.url, sent: sends.has(shot.key))
    }

    /// The drawing as stored, without its message when that has gone to a session.
    func withoutSentWords(_ stored: DrawingStore.Restored, of key: ScreenshotKey) -> DrawingStore.Restored {
        guard !stored.message.isEmpty, sends.settle(key, stored.message) else { return stored }
        return DrawingStore.Restored(drawing: stored.drawing, message: "", history: stored.history.withoutMessages)
    }

    private var sentFade: Double { Settings.shared.data.ui.agentTitleFade * Settings.shared.fadeScale }

    /// The picture has landed and its title shows. The line's words are read a moment later, off the
    /// frames of the landing.
    func showSentLineSoon() {
        guard titleView.content?.sent == true, let opening = opened else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
            guard let self, opened == opening, current != nil else { return }
            storeEmptiedField()
            showSentLine()
        }
    }

    private func showSentLine() {
        guard let shot = current else { return }
        let ui = Settings.shared.data.ui, line = titleView.sentLine
        let changed = line.set(sends.messages(shot.key), now: Date(), ui: ui)
        if changed, let frame = frameOnScreen { placeTitle(frame: frame) }
        line.show(true, duration: sentFade) { [weak self] in self?.titleView.drawAhead() }
        if changed, !line.sent.isEmpty { Log.write("[annotate] sent line shown sends=\(line.sent.count) \(titleView.sentBeside ? "beside the sender" : "on its own row")") }
        waitForNextAge()
    }

    /// "3 min ago" becomes "4 min ago" while the picture is open: the line fades out and in with it.
    private func waitForNextAge() {
        guard let opening = opened, !titleView.sentLine.sent.isEmpty else { return }
        sentAge?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, opened == opening, current != nil else { return }
            let line = titleView.sentLine
            guard line.says(at: Date()) else {
                return line.show(false, duration: sentFade) { [weak self] in
                    guard let self, opened == opening, current != nil else { return }
                    showSentLine()
                }
            }
            waitForNextAge()
        }
        sentAge = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 15, execute: work)
    }

    /// Settles which row the line takes, at the fitted frame. A line that changes rows fades in at its new place.
    func fitSentLine() {
        let ui = Settings.shared.data.ui, before = titleView.sentBeside
        titleView.fit(wrap: StackLayout.titleWrapWidth(frame: zoom.fitted, room: zoom.room, minimum: ui.agentTitleMinWidth,
                                                       indent: ui.annotationCornerRadius), ui: ui)
        guard titleView.sentBeside != before, titleView.sentLine.visible else { return }
        titleView.sentLine.show(false, duration: 0)
        titleView.sentLine.show(true, duration: sentFade)
    }

    func leaveSentLine() {
        finishLeaving()
        sentAge?.cancel()
        sentAge = nil
        sentWords.close()
        sentMenu?.menu.cancelTracking()
        sentMenu = nil
    }

    // MARK: A send arriving under the open picture

    /// The session has the last send's line, past taking back. Words in the field that went with it
    /// fade out of it, and the line above says them.
    func sendArrived(_ key: ScreenshotKey) {
        guard let shot = current, shot.key == key, let opening = opened else { return }
        let composing = (toolbar.fieldPanel.firstResponder as? NSTextView)?.hasMarkedText() == true
        let words = toolbar.model.message
        if !composing, toolbar.atSearch == nil, sends.settle(key, words) {
            leavingWords = words
            toolbar.model.messageLeaves = true
            DispatchQueue.main.asyncAfter(deadline: .now() + sentFade) { [weak self] in
                if self?.opened == opening { self?.finishLeaving() }
            }
        }
        guard windowUp, titleView.alphaValue > 0 || titleView.content == nil else { return }
        if titleView.content?.sent != true {
            var content = titleView.content ?? AgentTitleView.Content()
            content.sent = true
            titleView.set(content, ui: Settings.shared.data.ui)
            fitSentLine()
            titleView.show(true, duration: sentFade)
        }
        titleView.sentLine.show(false, duration: titleView.sentLine.visible ? sentFade : 0) { [weak self] in
            guard let self, opened == opening, current != nil else { return }
            showSentLine()
        }
    }

    /// Empties the field of the words that were fading out, unless they were edited meanwhile. A
    /// picture that closes during the fade empties it at once.
    func finishLeaving() {
        guard let words = leavingWords else { return }
        leavingWords = nil
        toolbar.model.messageLeaves = false
        if toolbar.model.message == words { emptyField() }
    }

    private func emptyField() {
        let undo = editor.history.undo
        editor.message(.messageSent)
        editor.timeline?.messageStepsLeft { depth in undo.prefix(depth).count { !$0.isMessage } }
        toolbar.model.restore(message: "")
        storeEmptiedField()
    }

    /// The words are gone from the drawing's file before the request's record says they left the
    /// field: the other way round, a crash between the two would bring them back as unsent.
    private func storeEmptiedField() {
        if toolbar.model.message != storedWords { storeMessage() }
        sends.keepSettled()
    }

    // MARK: Putting words back

    func wireSentLine() {
        let line = titleView.sentLine
        line.line.takesPress = { [weak self] in self.map { $0.canPutBack && $0.titleView.sentLine.sent.first?.words != nil } ?? false }
        line.line.onPress = { [weak self] in
            if let self, let newest = titleView.sentLine.sent.first { putBack(newest) }
        }
        line.line.onHover = { [weak self] in self?.pointAtSentLine($0) }
        line.earlier.takesPress = { [weak self] in self?.current != nil }
        line.earlier.onPress = { [weak self] in self?.showEarlierSends() }
    }

    private var canPutBack: Bool { current != nil && toolbar.model.controls.contains(.message) }

    /// The words join the message field where its caret is, as a paste, so Undo takes them out again.
    func putBack(_ sent: SentMessage) {
        guard canPutBack, let words = sent.typed ?? sent.words else { return }
        sentWords.close()
        toolbar.insertInMessage(words) { noteMessageEdit(.paste) }
        Log.write("[annotate] sent words put back characters=\(words.count)")
    }

    private func pointAtSentLine(_ inside: Bool) {
        let line = titleView.sentLine
        guard inside, current != nil, line.isCut, line.visible, let newest = line.sent.first, let root = titleView.superview, let frameView else {
            return sentWords.close()
        }
        if sentWords.superview !== root { root.addSubview(sentWords) }
        let left = line.convert(NSPoint(x: SentLineView.reach.width, y: 0), to: root).x
        sentWords.open(newest, at: NSPoint(x: left, y: frameView.frame.maxY - 4), right: max(frameView.frame.maxX, left) - 4,
                       ui: Settings.shared.data.ui)
    }

    private func showEarlierSends() {
        let line = titleView.sentLine, button = line.earlier
        guard line.sent.count > 1, let opening = opened else { return }
        let menu = SentMenu(Array(line.sent.dropFirst()), now: Date(), ui: Settings.shared.data.ui) { [weak self] sent in
            if self?.opened == opening { self?.putBack(sent) }
        }
        sentMenu = menu
        NSMenu.openATurnLater { [weak self] in
            guard let self, sentMenu === menu, current != nil else { return }
            menu.menu.popUp(positioning: nil, at: NSPoint(x: 0, y: -4), in: button)
            if sentMenu === menu { sentMenu = nil }
        }
    }

    var sentStateJSON: [String: Any]? {
        let line = titleView.sentLine
        guard current != nil, line.visible, let win = window, let newest = line.sent.first else { return nil }
        func onScreen(_ view: NSView) -> Any {
            StateReport.topLeft(win.convertToScreen(view.convert(view.bounds, to: nil)), primaryHeight: StateReport.primaryHeight)
        }
        return ["line": onScreen(line.line), "earlier": line.sent.count > 1 ? onScreen(line.earlier) : NSNull(), "sends": line.sent.count,
                "client": newest.client.rawValue, "replied": newest.replied, "words": newest.words?.count ?? 0, "cut": line.isCut,
                "beside": titleView.sentBeside, "pressable": line.line.takesPress(), "opacity": titleView.sentLine.alphaValue]
    }
}
