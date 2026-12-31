import AppKit

/// How a comment's words look in the popover's field, and in its rows but for a posted tag (`CommentWordsView`): each tag (`CommentTarget.tags`) at
/// `ui.pinTagWeight` in `tagColor`, the rest plain.
@MainActor
enum CommentWords {
    /// The accent colour, blended toward white by `ui.pinTagDarkLift` in Dark Mode, where the plain one
    /// is too dark to read as words. It is one instance for each lift: two dynamic colours are never
    /// equal, and a row whose words are unequal to the last ones fades.
    static var tagColor: NSColor {
        let lift = min(max(Settings.shared.data.ui.pinTagDarkLift, 0), 1)
        if let made, made.lift == lift { return made.color }
        let color = NSColor(name: nil) { appearance in
            var accent: NSColor?
            appearance.performAsCurrentDrawingAppearance { accent = NSColor.controlAccentColor.usingColorSpace(.sRGB) }
            let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            guard isDark, let accent else { return .controlAccentColor }
            func lifted(_ component: CGFloat) -> CGFloat { component + (1 - component) * lift }
            return NSColor(srgbRed: lifted(accent.redComponent), green: lifted(accent.greenComponent),
                           blue: lifted(accent.blueComponent), alpha: accent.alphaComponent)
        }
        made = (lift, color)
        return color
    }
    private static var made: (lift: Double, color: NSColor)?

    /// `words` in `color`, with their tags in `tagColor`.
    static func styled(_ words: String, color: NSColor, session: TagSession?) -> NSAttributedString {
        let styled = NSMutableAttributedString(string: words)
        style(styled, color: color, tagColor: tagColor, session: session)
        return styled
    }

    /// Styles `words` in place, leaving `marked`, what an input method is still composing, as it is.
    /// With no `session` nothing is a tag that sends.
    static func style(_ words: NSMutableAttributedString, color: NSColor, tagColor: NSColor, session: TagSession?,
                      except marked: NSRange? = nil) {
        let ui = Settings.shared.data.ui
        let length = words.length
        let plain = marked.map { [NSRange(location: 0, length: $0.location), NSRange(location: NSMaxRange($0), length: length - NSMaxRange($0))] }
            ?? [NSRange(location: 0, length: length)]
        words.beginEditing()
        for range in plain { words.addAttributes([.font: ui.pinWordsFont, .foregroundColor: color], range: range) }
        for tag in session == nil ? [] : CommentTarget.tags(in: words.string, session: session) {
            let isComposing = marked.map { NSIntersectionRange($0, tag.range).length > 0 } ?? false
            if !isComposing { words.addAttributes([.font: ui.pinTagFont, .foregroundColor: tagColor], range: tag.range) }
        }
        words.endEditing()
    }
}

/// The composer's field, which keeps where its caret was when its editing ended. Its words are
/// edited in a field editor of its own (`ComposerEditor`), and its tags are highlighted in both.
final class ComposerField: NSTextField {
    var endedSelection: NSRange?
    let editor = ComposerEditor()
    /// The session an `@` tags, nil when `@` is plain text.
    var session: TagSession? {
        didSet {
            guard session != oldValue else { return }
            editor.session = session
            styleWords()
        }
    }

    /// Its words are being replaced, so what its editor says meanwhile is not typing.
    private(set) var isTakingWords = false

    /// The person's words, without a name the editor offers.
    var words: String {
        get { currentEditor() == nil ? stringValue : editor.words }
        set {
            isTakingWords = true
            defer { isTakingWords = false }
            // Settling can offer a name for what was composed, so the offer goes after it.
            if currentEditor() != nil { editor.settle() }
            editor.endTyping()
            stringValue = newValue
            styleWords()
        }
    }

    override class var cellClass: AnyClass? {
        get { ComposerFieldCell.self }
        set {}
    }

    override func textDidEndEditing(_ notification: Notification) {
        let offered = editor.offersName
        editor.endTyping()
        endedSelection = (notification.object as? NSTextView)?.selectedRange()
        super.textDidEndEditing(notification)
        styleWords()
        if offered { editor.offerWent?() }
    }

    private func styleWords() {
        if currentEditor() != nil {
            editor.styleWords()
        } else if !stringValue.isEmpty {
            attributedStringValue = CommentWords.styled(stringValue, color: .labelColor, session: session)
        }
    }
}

private final class ComposerFieldCell: NSTextFieldCell {
    override func fieldEditor(for controlView: NSView) -> NSTextView? {
        (controlView as? ComposerField)?.editor ?? super.fieldEditor(for: controlView)
    }

    override func edit(withFrame rect: NSRect, in controlView: NSView, editor textObj: NSText, delegate: Any?, event: NSEvent?) {
        super.edit(withFrame: rect, in: controlView, editor: textObj, delegate: delegate, event: event)
        (textObj as? ComposerEditor)?.styleWords()
    }

    override func select(withFrame rect: NSRect, in controlView: NSView, editor textObj: NSText, delegate: Any?, start selStart: Int, length selLength: Int) {
        super.select(withFrame: rect, in: controlView, editor: textObj, delegate: delegate, start: selStart, length: selLength)
        (textObj as? ComposerEditor)?.styleWords()
    }

    override func accessibilityValue() -> Any? {
        (controlView as? ComposerField)?.words ?? super.accessibilityValue()
    }
}

/// The composer's field editor.
///
/// The field grows over `ui.pinFieldGrowDuration` after its words wrap, so for those frames its words
/// are taller than the field. AppKit's field editor scrolls to the caret's line then, and its clip view
/// scrolls back as the field grows, so the words jump up a line and fall back. This one leaves the words
/// still while the field grows to show them all, and scrolls to the caret once they are taller than the
/// field grows.
///
/// After an `@` that tags a session it offers the rest of the session's name, dimmed, after the caret
/// (`CommentTarget.completion`). The offer is laid out with the words, so they wrap and the caret sits
/// as they will once it is accepted, but it is not one of them: `words` leaves it out, it goes before
/// any other change reaches the text, and undo never holds it. While it shows, the caret is just before it.
final class ComposerEditor: NSTextView {
    /// The tallest the field grows to show its words, past which they scroll.
    var tallest: CGFloat = 0
    /// Another session's name takes the offered one's place, or comes after an `@` typed before there
    /// was a session, while the caret is still where typing left it.
    var session: TagSession? {
        didSet {
            guard session != oldValue else { return }
            dropOffer()
            if typedTo == selectedRange().location { offerName() }
        }
    }
    /// Where the last typed character left the caret, until the caret moves or the offer is put away.
    private var typedTo: Int?
    /// An offer went with no change to the words, so their height may have changed.
    var offerWent: (() -> Void)?
    /// An input method changed the word it is composing, which AppKit reports only once it is accepted.
    var composed: (() -> Void)?
    private var offer: (completion: CommentTarget.Completion, range: NSRange)?
    var offersName: Bool { offer != nil }
    private var isPlacingOffer = false
    private var lastChangeInserted = false
    /// What last took an offered name out, for the log.
    private var offerWentBy: String?
    private var fade: Tween?
    private var offerOpacity: CGFloat = 1

    init() {
        super.init(frame: .zero)
        isFieldEditor = true
    }

    override init(frame: NSRect, textContainer: NSTextContainer?) {
        super.init(frame: frame, textContainer: textContainer)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func scrollRangeToVisible(_ range: NSRange) {
        let fieldGrowsToShowAll = frame.height <= tallest
        if !fieldGrowsToShowAll { super.scrollRangeToVisible(range) }
    }

    // MARK: The words and their tags

    var words: String {
        guard let offer else { return string }
        return (string as NSString).replacingCharacters(in: offer.range, with: "")
    }

    /// The tags are found with the offered name in place, so an `@` and what is typed of the name stay
    /// highlighted while the name shows.
    func styleWords() {
        guard let textStorage else { return }
        CommentWords.style(textStorage, color: .labelColor, tagColor: CommentWords.tagColor, session: session,
                           except: hasMarkedText() ? markedRange() : nil)
        if let offer { textStorage.addAttribute(.foregroundColor, value: Self.offerColor(opacity: offerOpacity), range: offer.range) }
        typeInPlainWords()
    }

    /// Words typed or composed beside a tag would otherwise take its look.
    private func typeInPlainWords() {
        typingAttributes[.font] = Settings.shared.data.ui.pinWordsFont
        typingAttributes[.foregroundColor] = NSColor.labelColor
    }

    private static func offerColor(opacity: CGFloat) -> NSColor {
        let share = min(max(Settings.shared.data.ui.pinTagOfferOpacity, 0), 1) * opacity
        return SessionMenu.own(CommentWords.tagColor, opacity: share)
    }

    // MARK: The offered name

    /// Accepts the offered name as one change, which undo takes back in one step. `goesOn`: the person
    /// types on after it, so a space follows unless one is there.
    func acceptOffer(goesOn: Bool = false) {
        guard let completion = offer?.completion else { return }
        dropOffer()
        let next = (string as NSString).substring(from: NSMaxRange(completion.typed)).first
        let space = goesOn && next?.isWhitespace != true ? " " : ""
        breakUndoCoalescing()
        super.insertText(completion.name + space, replacementRange: completion.typed)
        breakUndoCoalescing()
    }

    /// Return on a tag alone: the name is accepted, and the caret waits a space after it for the words.
    func completeTag() {
        guard !hasMarkedText() else { return }
        acceptOffer(goesOn: true)
        let caret = selectedRange(), end = (string as NSString).length
        guard caret == NSRange(location: end, length: 0), string.last?.isWhitespace == false else { return }
        super.insertText(" ", replacementRange: caret)
    }

    /// The words with the offered name accepted, or nil while none is offered.
    var wordsWithOffer: String? {
        (offer?.completion).map { (words as NSString).replacingCharacters(in: $0.typed, with: $0.name) }
    }

    /// Takes the offered name out, leaving the words and the caret as they are.
    func dropOffer(by cause: String = #function) {
        guard let offer, let textStorage else { return }
        self.offer = nil
        offerWentBy = cause
        isPlacingOffer = true
        textStorage.replaceCharacters(in: offer.range, with: "")
        isPlacingOffer = false
    }

    /// The field's words are replaced, or its editing ends.
    func endTyping() {
        dropOffer()
        typedTo = nil
    }

    /// Takes the offered name out with no other change to come.
    private func dismissOffer(by cause: String = #function) {
        guard offer != nil else { return }
        typedTo = nil
        dropOffer(by: cause)
        styleWords()
        offerWent?()
    }

    private func offerName() {
        let caret = selectedRange()
        guard caret.length == 0, !hasMarkedText(),
              let completion = CommentTarget.completion(in: string, at: caret.location, session: session) else { return }
        show(completion)
    }

    private func show(_ completion: CommentTarget.Completion) {
        guard let textStorage else { return }
        let caret = NSMaxRange(completion.typed)
        offer = (completion, NSRange(location: caret, length: (completion.rest as NSString).length))
        isPlacingOffer = true
        textStorage.replaceCharacters(in: NSRange(location: caret, length: 0), with: completion.rest)
        setSelectedRange(NSRange(location: caret, length: 0))
        isPlacingOffer = false
        if completion.typed.length == 0 { arrive(completion) }
    }

    /// The name fades in as it first shows, and VoiceOver, which reads only the words, hears it.
    private func arrive(_ completion: CommentTarget.Completion) {
        fade?.stop()
        offerOpacity = 1
        guard let window else { return }
        NSAccessibility.post(element: window, notification: .announcementRequested, userInfo: [
            .announcement: "\(completion.name), press Tab to complete", .priority: NSAccessibilityPriorityLevel.medium.rawValue,
        ])
        let duration = Settings.shared.motionUI.pinPopoverDuration
        guard duration > 0 else { return }
        offerOpacity = 0
        let fade = Tween(initial: 0) { [weak self] opacity in
            guard let self else { return }
            offerOpacity = opacity
            if let offer { self.textStorage?.addAttribute(.foregroundColor, value: Self.offerColor(opacity: opacity), range: offer.range) }
        }
        self.fade = fade
        fade.animate(to: 1, duration: duration)
    }

    // MARK: What changes the words

    override func insertText(_ string: Any, replacementRange: NSRange) {
        let typed = (string as? NSAttributedString)?.string ?? string as? String
        if typed == " ", offer?.completion.spaceAccepts == true { acceptOffer() }
        super.insertText(string, replacementRange: replacementRange)
    }

    override func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
        dropOffer()
        super.setMarkedText(string, selectedRange: selectedRange, replacementRange: replacementRange)
        composed?()
    }

    /// A word an input method is composing stays as it stands, with the editing going on.
    func settle() {
        guard hasMarkedText() else { return }
        unmarkText()
        inputContext?.discardMarkedText()
        composed?()
    }

    /// Return and Esc reach the popover, which accepts the name as it posts.
    override func doCommand(by selector: Selector) {
        let posts = selector == #selector(insertNewline(_:)) || selector == #selector(cancelOperation(_:))
        guard offer != nil, !posts else { return super.doCommand(by: selector) }
        switch selector {
        case #selector(insertTab(_:)):
            acceptOffer(goesOn: true)
        case #selector(deleteBackward(_:)):
            dismissOffer()
        default:
            dismissOffer()
            super.doCommand(by: selector)
        }
    }

    /// Every change starts at the caret or before it, so its ranges still hold once the offer is out. One
    /// that reaches into the offer is refused.
    override func shouldChangeText(inRanges ranges: [NSValue], replacementStrings strings: [String]?) -> Bool {
        if let offer, ranges.contains(where: { NSMaxRange($0.rangeValue) > offer.range.location }) {
            dismissOffer()
            return false
        }
        dropOffer()
        lastChangeInserted = strings?.contains { !$0.isEmpty } ?? false
        return super.shouldChangeText(inRanges: ranges, replacementStrings: strings)
    }

    override func didChangeText() {
        let isUndo = undoManager?.isUndoing == true || undoManager?.isRedoing == true
        let caret = selectedRange()
        let isTyping = lastChangeInserted && !isUndo
        typedTo = isTyping ? caret.location : nil
        if isTyping { offerName() }
        styleWords()
        let typedAt = lastChangeInserted && caret.location > 0 && (string as NSString).character(at: caret.location - 1) == 64
        if typedAt { logOffer() }
        super.didChangeText()
    }

    /// Says a second after an `@` what became of the name it offers.
    private func logOffer() {
        offerWentBy = nil
        let offered = offer != nil, composing = hasMarkedText()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
            guard let self else { return }
            Log.write("[comments] typed @ session=\(session?.address.description ?? "none") offered=\(offered) composing=\(composing) shows=\(offer != nil) opacity=\(offerOpacity) went=\(offerWentBy ?? "none") key=\(window?.isKeyWindow == true)")
        }
    }

    /// The caret or a selection anywhere else takes the offer out first, so no selection holds part of it.
    override func setSelectedRanges(_ ranges: [NSValue], affinity: NSSelectionAffinity, stillSelecting: Bool) {
        if !isPlacingOffer, ranges.map(\.rangeValue) != typedTo.map({ [NSRange(location: $0, length: 0)] }) { typedTo = nil }
        guard let offer, !isPlacingOffer, ranges.map(\.rangeValue) != [NSRange(location: offer.range.location, length: 0)] else {
            super.setSelectedRanges(ranges, affinity: affinity, stillSelecting: stillSelecting)
            typeInPlainWords()
            return
        }
        func withoutOffer(_ location: Int) -> Int {
            location <= offer.range.location ? location : max(offer.range.location, location - offer.range.length)
        }
        let kept = ranges.map(\.rangeValue).map { range in
            let start = withoutOffer(range.location)
            return NSValue(range: NSRange(location: start, length: withoutOffer(NSMaxRange(range)) - start))
        }
        dismissOffer()
        super.setSelectedRanges(kept, affinity: affinity, stillSelecting: stillSelecting)
        typeInPlainWords()
    }

    /// Words dragged in land where the pointer sees them, which the offer would move.
    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
        dismissOffer()
        return super.draggingEntered(sender)
    }

    // MARK: VoiceOver reads the words alone

    override func accessibilityValue() -> String? { words }

    override func accessibilityNumberOfCharacters() -> Int { (words as NSString).length }

    override func accessibilityString(for range: NSRange) -> String? {
        let words = words as NSString
        return words.substring(with: NSIntersectionRange(range, NSRange(location: 0, length: words.length)))
    }

    override func accessibilityAttributedString(for range: NSRange) -> NSAttributedString? {
        accessibilityString(for: range).map(NSAttributedString.init(string:))
    }
}
