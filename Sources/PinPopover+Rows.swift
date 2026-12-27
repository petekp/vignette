import AppKit

extension PinPopover {
    /// The rows over the field: who resolved the pin, its comments but the one being edited, with a
    /// line between two, and the agent at work. A row whose comment is still there stays and moves.
    func showComments(of pin: Pin, editing: Int?, over duration: Double) {
        let ui = Settings.shared.data.ui
        var rows: [NSView] = []
        var rowsNow: [UUID: CommentRow] = [:]
        var separatorsNow: [String: NSView] = [:]
        func separator(_ key: String) {
            let line = separators[key] ?? Self.separator(width: Self.rowWidth)
            separatorsNow[key] = line
            rows.append(line)
        }
        if pin.isResolved { rows.append(resolveControls.resolvedLine) }
        firstRow = nil
        for (index, comment) in pin.comments.enumerated() where index != editing {
            if !rowsNow.isEmpty { separator("line \(comment.id)") }
            let author = PinHoverCard.Words.writer(comment, capitalized: true)
            let row = commentRows[comment.id].flatMap { $0.author == author ? $0 : nil } ?? makeRow(comment, author: author)
            row.press = { [weak self] in self?.send(.edit(index)) }
            row.delete = { [weak self] in self?.send(.delete(index)) }
            row.resolve = { [weak self] in self?.resolvePressed() }
            let first = rowsNow.isEmpty
            if first { firstRow = row }
            let words = rowWords(comment)
            let agentAtWork = words.posted.tags.isEmpty ? nil : live.workingOn[comment.id]
            row.show(words: words.posted, isWorkedOn: agentAtWork != nil, status: words.status, note: words.note, clock: words.clock, over: duration)
            row.show(resolve: first ? resolveAction : nil, over: duration)
            row.setAccessibilityLabel(([author, PinHoverCard.Words.ago(comment, now: opened)].compactMap { $0 }.filter { !$0.isEmpty }
                                       + [words.status, agentAtWork.map(PinLiveComments.isWorking), words.note].compactMap { $0 }).joined(separator: ", ") + ": \(comment.text)")
            rowsNow[comment.id] = row
            rows.append(row)
        }
        if let client = live.working, !tagShowsWork(on: pin) {
            if !rowsNow.isEmpty { separator("line working") }
            let row = working.flatMap { $0.client == client ? $0.row : nil }
                ?? Self.workingRow(client, avatarSize: ui.pinAvatarSize, gap: ui.pinNameGap)
            working = (client, row)
            rows.append(row)
        } else {
            working = nil
        }
        for (id, row) in commentRows where rowsNow[id] !== row { row.clearActions() }
        commentRows = rowsNow
        separators = separatorsNow
        self.rows = rows
        showComposerIndent(rowsShown: !rows.isEmpty, over: duration)
    }

    /// Whether a tag on `pin` says the agent is at work, so no row does. A comment open in the field counts,
    /// so that no row comes and goes with the edit.
    private func tagShowsWork(on pin: Pin) -> Bool {
        !pin.isResolved && pin.comments.contains { live.workingOn[$0.id] != nil && !rowWords($0).posted.tags.isEmpty }
    }

    /// A comment's words, in the secondary label colour on a resolved pin, whose comments are done
    /// with, the tags that sent the person's own highlighted; and what its delivery says.
    private func rowWords(_ comment: Pin.Comment) -> (posted: CommentWords.Posted, status: String?, note: String?, clock: Bool) {
        let delivery = live.shown[comment.id]
        let resolved = shownState?.resolved != nil
        let posted = CommentWords.posted(comment.text, color: resolved ? .secondaryLabelColor : .labelColor, muted: resolved,
                                         session: comment.agent ? nil : delivery?.session)
        return (posted, delivery?.words, delivery?.note,
                delivery?.noteHasClock ?? false)
    }

    private func makeRow(_ comment: Pin.Comment, author: String) -> CommentRow {
        let ui = Settings.shared.data.ui
        let avatar = NSImageView()
        avatar.imageScaling = .scaleProportionallyUpOrDown
        avatar.wantsLayer = true
        avatar.layer?.cornerRadius = ui.pinAvatarSize / 2
        avatar.layer?.masksToBounds = true
        PinHoverCard.paint(avatar, as: comment.writer)
        let name = NSTextField(labelWithString: author)
        name.font = ui.pinNameFont
        name.textColor = .labelColor
        name.lineBreakMode = .byTruncatingTail
        let time = NSTextField(labelWithString: PinHoverCard.Words.ago(comment, now: opened) ?? "")
        time.font = ui.pinDetailFont
        time.textColor = ui.pinDetailColor
        time.lineBreakMode = .byTruncatingTail
        let words = CommentWordsView(font: ui.pinWordsFont, wrapsAt: Self.rowWidth - Self.wordsIndent)
        return CommentRow(author: author, avatar: avatar, name: name, time: time, words: words, width: Self.rowWidth,
                          avatarSize: ui.pinAvatarSize, deleteSize: ui.pinDeleteSize,
                          gaps: (name: ui.pinNameGap, time: ui.pinTimeGap, words: ui.pinWordsGap, trash: ui.pinPopoverSpacing))
    }
}
