import AppKit

extension LiveInk {
    // MARK: Dismissing and actions

    /// A reply's popover while it is up, and its body in global top-left points.
    typealias ShownReply = (popover: ReplyPopover, note: CGRect)

    func shownReply(of ask: LiveAsks.Ask) -> ShownReply? {
        guard let say = ask.say, asks.answer(of: say.id) == ask.id, !asks.isFinishing(say.id),
              let popover = windows.popover(of: say.id) ?? surfaces.lazy.compactMap({ $0.overlay.popover(of: say.id) }).first,
              let note = popover.globalFrame
        else { return nil }
        return (popover, note)
    }

    func shownReplies() -> [LiveAsks.Ask.ID: ShownReply] {
        Dictionary(uniqueKeysWithValues: asks.asks.compactMap { ask in shownReply(of: ask).map { (ask.id, $0) } })
    }

    /// Whether some ask's reply is an answer on the screen, in sight or not.
    var hasReply: Bool { asks.asks.contains { ask in ask.say.map { asks.answer(of: $0.id) == ask.id } ?? false } }

    /// Follows the pointer for as long as an answer is up, in sight or not, to show the × over the
    /// reply it is on, and keeps each answer's actions at its reply's foot as its window moves.
    func watchPointer() {
        guard pointerWatch.isEmpty else { return }
        // The reply's popover can move with its window, or fade, while the pointer is still.
        replyWatch = NotificationCenter.default.addObserver(forName: .liveReplyChanged, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.pointerMoved() }
        }
        let moved: (NSEvent) -> Void = { [weak self] _ in MainActor.assumeIsolated { self?.pointerMoved() } }
        if let global = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged], handler: moved) {
            pointerWatch.append(global)
        }
        if let local = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved], handler: { event in moved(event); return event }) {
            pointerWatch.append(local)
        }
    }

    func stopWatchingPointer() {
        pointerWatch.forEach(NSEvent.removeMonitor)
        pointerWatch = []
        replyWatch.map(NotificationCenter.default.removeObserver)
        replyWatch = nil
        hideDismissButton()
        for id in actionsPanels.keys { hideActions(of: id) }
    }

    func pointerMoved() {
        let replies = shownReplies()
        showActions(replies)
        guard !isInking else { return hideDismissButton() }
        let mouse = NSEvent.mouseLocation
        let point = CGPoint(x: mouse.x, y: StateReport.primaryHeight - mouse.y)
        let under = Self.dismissTarget(at: point, in: asks, replies: replies, dismissing: dismissing,
                                       buttonFrame: dismissButton?.globalFrame)
        guard let under else { return hideDismissButton() }
        let note = under.reply.note
        if let dismissButton, dismissing == under.id {
            under.reply.popover.carry(dismissButton)
            dismissButton.place(at: CGPoint(x: note.maxX, y: note.minY))
        } else {
            hideDismissButton()
            let button = LiveDismissButton(at: CGPoint(x: note.maxX, y: note.minY), over: under.reply.popover)
            let id = under.id
            button.onClick = { [weak self] in
                Log.write("[live-ink] answer dismissed by its × id=\(id)")
                self?.closeAnswer(id)
            }
            dismissButton = button
            dismissing = id
        }
    }

    func hideDismissButton() {
        dismissButton?.hide()
        dismissButton = nil
        dismissing = nil
    }

    /// Shows each answer's buttons in the room kept at its reply's foot, or moves them there, and hides
    /// those whose reply is not among `replies`.
    private func showActions(_ replies: [LiveAsks.Ask.ID: ShownReply]) {
        for id in actionsPanels.keys where replies[id] == nil { hideActions(of: id) }
        for ask in asks.asks where ask.phase == .answered {
            guard let shown = replies[ask.id] else { continue }
            let reply = shown.popover, note = shown.note
            let insets = ReplyContent.insets
            let corner = CGPoint(x: note.minX + insets.left, y: note.maxY - insets.bottom - LiveAnswerActions.height)
            let width = note.width - insets.left - insets.right
            if let panel = actionsPanels[ask.id] {
                reply.carry(panel)
                panel.place(at: corner, width: width)
                continue
            }
            // They come with the reply's first step, so one pass does not make them and draw the answer too.
            guard !reply.isAboutToGrow else { continue }
            let id = ask.id
            let panel = LiveAnswerActions(ask.actions, answerer: NoteBadge.label(for: ask.say?.agentName), at: corner, width: width,
                                          over: reply, draft: ask.draft)
            panel.onPick = { [weak self] action in self?.respond(action, by: .action(action), to: id) }
            panel.onReply = { [weak self] words in self?.respond(words, by: .reply, to: id) }
            let replyID = ask.say?.id
            panel.onDraft = { [weak self] words in _ = self?.asks.reduce(.drafted(words, reply: replyID)) }
            panel.onTyped = { [weak self] in self?.veil.lift(because: "a letter was typed in a reply") }
            panel.onPoint = { [weak self] action in self?.point(at: action, of: id) }
            panel.onEscape = { [weak self] in self?.escape() }
            actionsPanels[id] = panel
        }
    }

    func hideActions(of id: LiveAsks.Ask.ID) {
        guard let panel = actionsPanels.removeValue(forKey: id) else { return }
        point(at: nil, of: id)
        panel.hide()
    }
}
