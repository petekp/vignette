import AppKit

/// The comment open by a pin, in a panel of its own (`PinPopoverWindow`): its comments, oldest first,
/// each one a click away from being edited and with a Delete of its own, and under them the composer, the
/// field a comment is written in, a capsule with its post button inside. A ✓ on the first comment resolves the pin, posting the
/// field's words first while it holds some. A resolved pin's popover opens on who resolved it, its
/// comments are muted, and its ✓ reopens it. Every change in it moves (`PinPopoverColumn`). Its keys
/// are the composer's (`EditorCore.ComposerInput`): Return posts, Shift+Return or Option+Return breaks
/// the line, Cmd+Return posts and finishes, and Esc posts and closes.
@MainActor
final class PinPopover: NSObject, NSTextFieldDelegate {
    static var width: CGFloat { Settings.shared.data.ui.pinPopoverWidth }
    private static var inset: CGFloat { Settings.shared.data.ui.pinPopoverInset }
    static var rowWidth: CGFloat { width - 2 * inset }
    let pin: Pin.ID
    let window: PinPopoverWindow
    let column: PinPopoverColumn
    let field = ComposerField()
    let post = NSButton()
    private var composer = NSView()
    /// Who resolved the pin, over its comments.
    let resolveControls: PinResolveControls
    var shownState: (resolved: Pin.Resolution?, number: Int)?
    let send: (EditorCore.ComposerInput) -> Void
    var shown: (comments: [Pin.Comment], editing: Int?)?
    var live = PinLiveComments()
    /// The rows over the composer, and the views they reuse from one change to the next.
    var rows: [NSView] = []
    var commentRows: [UUID: CommentRow] = [:]
    var separators: [String: NSView] = [:]
    var working: (client: AgentClient, row: NSView)?
    /// The comment that carries the ✓.
    weak var firstRow: CommentRow?
    /// When the popover opened: each comment's time is said as of then, and holds still while it is open.
    let opened = Date()
    /// One line of the field's words, and the field's height, which grows with them up to
    /// `ui.pinComposerLines` lines.
    var lineHeight: CGFloat = 0
    var fieldHeight: NSLayoutConstraint?
    /// Where the capsule starts and how wide the field is. Both follow `composerIndent`, which is where
    /// the capsule is going, and `indentTween` moves them there.
    var capsuleLeading: NSLayoutConstraint?
    var fieldWidthConstraint: NSLayoutConstraint?
    var composerIndent = PinPopover.capsuleIndent(rowsShown: true)
    var indentTween: Tween?
    /// The field held words when it was last shown, so its placeholder was out of sight.
    var wordsHidPlaceholder = false
    /// Closed, so what the field says as it goes changes nothing.
    private(set) var closing = false
    /// False while the popover the editor opened on its own leaves the keys with the editor, until
    /// the person acts on it.
    private var takesKeys: Bool
    /// The view it is open over, whose window has the keys while it does not.
    private weak var host: NSView?
    /// What becomes of the keys once it comes back with its pin.
    private enum KeysOnReturn {
        case stay
        /// The person was typing in it as its pin went: it takes them if the editor's window still has them.
        case typingGoesOn
        /// The person opened its pin while that was out of view: it takes them, whoever has them.
        case wereAskedFor
    }

    private var keysOnReturn = KeysOnReturn.stay
    /// Its pin is out of view, and typing is meant for it: no other window has taken the keys since.
    var typesOnReturn: Bool { keysOnReturn != .stay }
    private var keyWatch: NSObjectProtocol?
    /// Keys pressed for the field while the popover was still on its way back, which it takes as it comes.
    private var waitingKeys: [NSEvent] = []
    /// The field's words with those of `waitingKeys`, which the core has as the draft.
    private var waitingWords = ""
    /// `Composer.reopened` as last shown.
    private(set) var reopened: Int

    /// `zoom` takes the editor's zoom keys while the field has the keys.
    init(pin: Pin, composer: EditorCore.Composer, live: PinLiveComments, send: @escaping (EditorCore.ComposerInput) -> Void,
         zoom: @escaping (EditorCore.ZoomRequest) -> Void) {
        self.pin = pin.id
        self.send = send
        let ui = Settings.shared.data.ui
        resolveControls = PinResolveControls(width: Self.rowWidth)
        takesKeys = composer.takesKeys
        reopened = composer.reopened
        column = PinPopoverColumn(width: Self.width, inset: Self.inset, spacing: ui.pinPopoverSpacing)
        window = PinPopoverWindow(column, metrics: Self.metrics)
        super.init()
        field.isBezeled = false
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.textColor = .labelColor
        field.isEditable = true
        field.font = ui.pinWordsFont
        field.usesSingleLineMode = false
        field.cell?.wraps = true
        field.cell?.isScrollable = false
        field.lineBreakMode = .byWordWrapping
        // The field editor's clip view reaches 2 points above the field, so a field scrolled past
        // `ui.pinComposerLines` lines would show the bottom of the line above its first.
        field.clipsToBounds = true
        field.preferredMaxLayoutWidth = Self.fieldWidth(indent: composerIndent)
        field.delegate = self
        field.editor.offerWent = { [weak self] in
            guard let self, !closing else { return }
            sendDraft()
            fit(over: Settings.shared.motionUI.pinPopoverDuration)
        }
        field.editor.composed = { [weak self] in self?.wordsChanged() }
        field.setAccessibilityLabel(pin.number > 0 ? "Comment on pin \(pin.number)" : "Comment on new pin")
        column.commandReturn = { [weak self] in self?.sendWords(.finish) }
        column.zoom = zoom
        column.onTarget = { [weak self] height in
            guard let self else { return }
            window.want(PinPopoverPlace.Wanted(height: height, grown: height + tallestField - (fieldHeight?.constant ?? lineHeight)))
        }
        column.onHeight = { [weak self] height in self?.window.step(to: height) }
        window.onCut = { [weak self] top in self?.column.cut(top: top) }
        window.panel.onCancel = { [weak self] in self?.sendWords(.close) }
        window.onAway = { [weak self] in self?.wentAway() }
        window.onBack = { [weak self] wasShown in self?.cameBack(wasShown: wasShown) }
        column.onSettle = { [weak self] in self?.commentRows.values.forEach { $0.readPointer() } }
        let size = ui.pinPostSize
        post.isBordered = false
        post.image = NSImage(systemSymbolName: "arrow.up.circle.fill", accessibilityDescription: "Post comment")?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: size * ui.pinPostSymbolSize, weight: .regular))
        post.imageScaling = .scaleProportionallyDown
        post.target = self
        post.action = #selector(postPressed)
        post.toolTip = "Post comment"
        self.composer = composerRow(postSize: size, padding: ui.pinFieldPadding)
        update(pin, composer: composer, live: live)
    }

    private static var metrics: PinPopoverPlace.Metrics {
        let ui = Settings.shared.data.ui, layout = NSLayoutManager()
        let wordsLine = layout.defaultLineHeight(for: ui.pinWordsFont), nameLine = layout.defaultLineHeight(for: ui.pinNameFont)
        let threeLineComment = max(ui.pinAvatarSize, (ui.pinAvatarSize + nameLine) / 2 + ui.pinWordsGap + 3 * wordsLine)
        let fieldOnly = 2 * inset + capsuleHeight, fullField = fieldOnly + (composerLines - 1) * wordsLine
        return PinPopoverPlace.Metrics(width: width, arrow: ui.pinPopoverArrow, arrowHalf: ui.pinPopoverArrow * PopoverOutline.footShare,
                                       corner: ui.pinPopoverCorner, gap: ui.annotationToolbarGap, fieldOnly: fieldOnly.rounded(.up),
                                       roomy: (fullField + ui.pinPopoverSpacing + threeLineComment).rounded(.up), standOff: PopoverOutline.standOff)
    }

    // MARK: The keys

    /// Opens by the pin that `around` describes, in `view`'s coordinates. With `takesKeys` false the keys
    /// stay with `view`'s window until the person acts on the popover.
    func open(_ around: PinPopoverPlace.Surroundings, over view: NSView) {
        host = view
        window.open(around, over: view)
        if window.isAway { watchKeys(takesKeys ? .wereAskedFor : .stay) } else if takesKeys { takeKeys() }
    }

    /// Opens it again while it is still closing. False when that takes a new one (`PinPopoverWindow.reopen`).
    func reopen(_ pin: Pin, composer: EditorCore.Composer, live: PinLiveComments, around: PinPopoverPlace.Surroundings) -> Bool {
        guard closing, window.reopen(around) else { return false }
        closing = false
        (takesKeys, reopened) = (composer.takesKeys, composer.reopened)
        update(pin, composer: composer, live: live)
        window.panel.forgetUndo()
        if takesKeys { takeKeys() }
        return true
    }

    /// The keys go to the field, with the caret or the selection where it was, where AppKit would select
    /// all the words.
    func takeKeys() {
        guard let panel = field.window, window.isOpen, !window.isAway else { return }
        panel.makeKey()
        guard field.currentEditor() == nil else { return }
        panel.makeFirstResponder(field)
        guard let editor = field.currentEditor() else { return }
        let length = (editor.string as NSString).length
        let kept = field.endedSelection ?? NSRange(location: length, length: 0)
        let location = min(kept.location, length)
        editor.selectedRange = NSRange(location: location, length: min(kept.length, length - location))
    }

    /// Whether it holds words that closing would post: a comment not posted, or a posted one changed.
    var hasUnsentWords: Bool {
        guard waitingKeys.isEmpty else { return true }
        let posted = shown.flatMap { shown in shown.editing.flatMap { shown.comments.indices.contains($0) ? shown.comments[$0].text : nil } } ?? ""
        return field.words.trimmingCharacters(in: .whitespacesAndNewlines) != posted.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// A key pressed on the picture that was meant for the field. The field takes it once the popover is
    /// back in view. The core has its words meanwhile, so whatever closes the popover first posts them.
    func type(_ event: NSEvent) {
        guard !window.isAway else {
            waitingKeys.append(event)
            waitingWords = wordsWithWaitingKeys
            return send(.changed(waitingWords, offered: nil, isOnlyTag: CommentTarget.isOnlyTag(waitingWords, session: field.session)))
        }
        takeKeys()
        guard field.currentEditor() != nil else { return }
        if event.modifierFlags.contains(.command) {
            NSApp.mainMenu?.performKeyEquivalent(with: event)
        } else if EditorCore.Key(keyCode: event.keyCode, characters: nil) == .returnKey {
            // Only a Return that breaks the line comes here. The field would look for its Shift on the event being handled now.
            field.editor.insertNewlineIgnoringFieldEditor(nil)
        } else {
            field.editor.keyDown(with: event)
        }
    }

    /// The field's words once it takes the characters, line breaks and Deletes of `waitingKeys`.
    private var wordsWithWaitingKeys: String {
        let words = NSMutableString(string: field.words), end = NSRange(location: words.length, length: 0)
        var selection = field.currentEditor()?.selectedRange ?? field.endedSelection ?? end
        if NSMaxRange(selection) > words.length { selection = end }
        for event in waitingKeys where event.modifierFlags.isDisjoint(with: [.command, .control]) {
            let typed: String
            switch EditorCore.Key(keyCode: event.keyCode, characters: event.characters) {
            case .character: typed = event.characters ?? ""
            case .returnKey: typed = "\n"
            case .delete:
                typed = ""
                if selection.length == 0, selection.location > 0 { selection = words.rangeOfComposedCharacterSequence(at: selection.location - 1) }
            default: continue
            }
            words.replaceCharacters(in: selection, with: typed)
            selection = NSRange(location: selection.location + (typed as NSString).length, length: 0)
        }
        return words as String
    }

    /// Its pin went out of view, and the editor's window takes the keys. The field stays as it is, with its
    /// caret and its undo. A word an input method is composing is kept as it stands.
    private func wentAway() {
        let typing = window.panel.isKeyWindow
        if field.currentEditor() != nil { field.editor.settle() }
        window.giveKeysBack()
        watchKeys(typing ? .typingGoesOn : .stay)
        announce("Comment hidden")
    }

    private func announce(_ words: String) {
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested,
                             userInfo: [.announcement: words, .priority: NSAccessibilityPriorityLevel.medium.rawValue])
    }

    private func cameBack(wasShown: Bool) {
        if wasShown { announce("Comment shown") }
        let takes = switch keysOnReturn {
        case .stay: false
        case .typingGoesOn: host?.window?.isKeyWindow == true
        case .wereAskedFor: true
        }
        let keys = waitingKeys, words = waitingWords
        stopWatchingKeys()
        if takes {
            takeKeys()
            keys.forEach(type)
        } else if !keys.isEmpty {
            field.words = words
            wordsChanged()
        }
    }

    private func watchKeys(_ onReturn: KeysOnReturn) {
        stopWatchingKeys()
        keysOnReturn = onReturn
        keyWatch = NotificationCenter.default.addObserver(forName: NSWindow.didBecomeKeyNotification, object: nil, queue: .main) { [weak self] note in
            let window = note.object as? NSWindow
            MainActor.assumeIsolated {
                guard let self, window !== self.host?.window else { return }
                self.keysOnReturn = .stay
            }
        }
    }

    private func stopWatchingKeys() {
        keysOnReturn = .stay
        if let keyWatch { NotificationCenter.default.removeObserver(keyWatch) }
        keyWatch = nil
        waitingKeys = []
    }

    func update(_ pin: Pin, composer: EditorCore.Composer, live: PinLiveComments) {
        window.panel.name(pin.number > 0 ? "Comments on pin \(pin.number)" : "Comment on new pin")
        let duration = Settings.shared.motionUI.pinPopoverDuration
        let sessionChanged = field.session != live.session
        let offered = sessionChanged ? field.editor.wordsWithOffer : nil, wasOnlyTag = sessionChanged && isOnlyTag
        field.session = live.session
        if sessionChanged, field.editor.wordsWithOffer != offered || isOnlyTag != wasOnlyTag { offerChanged() }
        // Keys wait for the words they were pressed over: once the core has posted those, it has posted the keys' too.
        if composer.draft != waitingWords { waitingKeys = [] }
        if waitingKeys.isEmpty, field.words != composer.draft { field.words = composer.draft }
        let stateChanged = shownState.map { $0.resolved != pin.resolved || $0.number != pin.number } ?? true
        if stateChanged { showState(of: pin, over: duration) }
        let rowsChanged = stateChanged || shown?.comments != pin.comments || shown?.editing != composer.editing || self.live != live
        if rowsChanged {
            shown = (pin.comments, composer.editing)
            self.live = live
            showComments(of: pin, editing: composer.editing, over: duration)
        }
        // The person acted on a popover the editor opened without the keys, or opened its pin again.
        let tookKeys = composer.takesKeys && (!takesKeys || composer.reopened > reopened)
        reopened = composer.reopened
        if tookKeys {
            takesKeys = true
            if window.isAway { keysOnReturn = .wereAskedFor } else { field.window?.makeKey() }
        }
        // The field takes the keys unless a view still shown holds them: a row, or a button on it,
        // pressed from the keyboard may have gone with the rows.
        if rowsChanged || tookKeys, let window = field.window, window.isKeyWindow, field.currentEditor() == nil {
            let focus = window.firstResponder as? NSView
            let focusIsShown = focus.map { view in (rows + [self.composer]).contains { view.isDescendant(of: $0) } } ?? false
            if !focusIsShown { window.makeFirstResponder(field) }
        }
        showPlaceholder(resolved: pin.isResolved, over: duration)
        showPostable(over: duration)
        fit(over: duration)
    }

    /// The sessions changed the offered name, or whether the words are only a tag, with no key pressed. The core learns it a turn later, since
    /// it is updating the popover now, unless it already has words the field has yet to take.
    private func offerChanged() {
        DispatchQueue.main.async { [weak self] in
            guard let self, !closing, waitingKeys.isEmpty else { return }
            sendDraft()
        }
    }

    /// The post button works only when the field holds words beside a tag: an empty Return is how a comment is deleted or the popover closed.
    func showPostable(over duration: Double) {
        post.isEnabled = replying
        post.contentTintColor = post.isEnabled ? .controlAccentColor : .tertiaryLabelColor
        firstRow?.show(resolve: resolveAction, over: duration)
    }

    private var replying: Bool { !isOnlyTag && !field.words.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    /// Whether the field tags a session and says nothing else, with the offered name accepted.
    var isOnlyTag: Bool { CommentTarget.isOnlyTag(field.editor.wordsWithOffer ?? field.words, session: field.session) }

    /// What the ✓ does, which a new pin goes without.
    var resolveAction: ResolveAction? {
        guard let shownState, shownState.number > 0 else { return nil }
        return shownState.resolved == nil ? .resolve(replying: replying) : .reopen
    }

    private func showState(of pin: Pin, over duration: Double) {
        shownState = (pin.resolved, pin.number)
        window.panel.glass.light.color = PinShading.color(of: pin.maker, resolved: pin.isResolved, markStyle: Settings.shared.data.ui.markStyle)
        resolveControls.show(pin, now: opened, over: duration)
    }

    @objc private func postPressed() { sendWords(.post) }

    func resolvePressed() { sendWords(shownState?.resolved == nil ? .resolve : .reopen) }

    func close(gone: @escaping () -> Void = {}) {
        closing = true
        if field.currentEditor() != nil { field.editor.settle() }
        stopWatchingKeys()
        window.close(gone: gone)
    }

    /// The rows and the composer, the field at its words' height, moving to their places over `duration`.
    /// The composer is laid out first: while the field is edited, its words wrap at the field's laid-out
    /// width, which lags the width `showComposerIndent` gave it until the next layout pass.
    func fit(over duration: Double) {
        composer.layoutSubtreeIfNeeded()
        field.editor.tallest = tallestField
        fieldHeight?.constant = wrappedHeight
        let ui = Settings.shared.motionUI
        column.show(rows, foot: composer, over: duration, growth: .init(duration: ui.pinFieldGrowDuration, power: ui.pinFieldGrowEase))
    }
}
