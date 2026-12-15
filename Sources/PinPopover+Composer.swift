import AppKit

extension PinPopover {
    /// The capsule round the field and the post button. The button sits inside its trailing end,
    /// `padding` from its edge, centred on the field's last line, so one line of words, its placeholder
    /// and its caret sit on the capsule's centre line with the button, and the button stays beside the
    /// last line as the words wrap. While a row with an avatar is shown, the capsule starts left of the writers'
    /// names, so the field's words start at the names' left edge, as the comments' words do, as far as the
    /// row's own edge allows (`capsuleIndent`). While none is, it starts at the popover content's left edge
    /// (`showComposerIndent`).
    func composerRow(postSize: CGFloat, padding: CGFloat) -> NSView {
        let row = NSView()
        let capsule = ComposerCapsule(radius: Self.capsuleHeight / 2)
        capsule.press = { [weak self] in self?.takeKeys() }
        for (view, parent) in [(capsule, row), (field, capsule), (post, capsule)] as [(NSView, NSView)] {
            view.translatesAutoresizingMaskIntoConstraints = false
            parent.addSubview(view)
        }
        lineHeight = field.intrinsicContentSize.height
        let lift = max(0, (Self.capsuleHeight - lineHeight) / 2)
        let height = field.heightAnchor.constraint(equalToConstant: lineHeight)
        // Below required, so the capsule follows its slot as the popover grows to a new line (`PinPopoverColumn`).
        height.priority = .init(999)
        fieldHeight = height
        let leading = capsule.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: composerIndent)
        let width = field.widthAnchor.constraint(equalToConstant: Self.fieldWidth(indent: composerIndent))
        capsuleLeading = leading
        fieldWidthConstraint = width
        [row.widthAnchor.constraint(equalToConstant: Self.rowWidth), leading,
                                     capsule.trailingAnchor.constraint(equalTo: row.trailingAnchor),
                                     capsule.topAnchor.constraint(equalTo: row.topAnchor), capsule.bottomAnchor.constraint(equalTo: row.bottomAnchor),
                                     field.leadingAnchor.constraint(equalTo: capsule.leadingAnchor, constant: Self.textInset),
                                     width, height,
                                     field.topAnchor.constraint(equalTo: capsule.topAnchor, constant: lift),
                                     field.bottomAnchor.constraint(equalTo: capsule.bottomAnchor, constant: -lift),
                                     post.trailingAnchor.constraint(equalTo: capsule.trailingAnchor, constant: -padding),
                                     post.centerYAnchor.constraint(equalTo: field.bottomAnchor, constant: -lineHeight / 2),
                                     post.widthAnchor.constraint(equalToConstant: postSize), post.heightAnchor.constraint(equalToConstant: postSize)].forEach { $0.isActive = true }
        return row
    }

    /// A one-line capsule's height: the post button with the padding round it.
    private static var capsuleHeight: CGFloat {
        let ui = Settings.shared.data.ui
        return ui.pinPostSize + 2 * ui.pinFieldPadding
    }

    /// Where the words start inside the capsule, clear of its round end.
    private static var textInset: CGFloat { capsuleHeight / 2 * Settings.shared.data.ui.pinFieldTextInset }

    /// Where the capsule starts from the row's left edge. While a row is shown, that is `textInset` left of
    /// the names' edge, so the field's words start where the comments' words do. Both are text fields in
    /// the same font, which inset their words alike. It goes no further left than the row's own edge.
    static func capsuleIndent(rowsShown: Bool) -> CGFloat {
        rowsShown ? max(0, wordsIndent - textInset) : 0
    }

    /// The field's width with the capsule starting `indent` from the row's left edge: the capsule's, less
    /// where its words start, the post button and the padding on each side of the button.
    static func fieldWidth(indent: CGFloat) -> CGFloat {
        let ui = Settings.shared.data.ui
        return rowWidth - indent - textInset - ui.pinPostSize - 2 * ui.pinFieldPadding
    }

    /// Moves the capsule's left edge to `capsuleIndent(rowsShown:)`, on the popover's spring, or at once
    /// when `duration` is 0 or the field is not on screen. The field's width follows, so its words wrap
    /// where its width says. A capsule that moved on the spring fits the field to its words again once it
    /// settles.
    func showComposerIndent(rowsShown: Bool, over duration: Double) {
        let target = Self.capsuleIndent(rowsShown: rowsShown)
        guard target != composerIndent else { return }
        composerIndent = target
        let place: (CGFloat) -> Void = { [weak self] indent in
            guard let self else { return }
            let width = Self.fieldWidth(indent: indent)
            self.capsuleLeading?.constant = indent
            self.fieldWidthConstraint?.constant = width
            self.field.preferredMaxLayoutWidth = width
        }
        guard duration > 0, field.window != nil, let current = capsuleLeading?.constant else {
            indentTween?.stop()
            indentTween = nil
            place(target)
            return
        }
        let tween = indentTween ?? Tween(initial: current, apply: place)
        indentTween = tween
        tween.animate(to: target, duration: duration) { [weak self] in self?.fit(over: duration) }
    }

    private var composerLines: CGFloat { max(1, Settings.shared.data.ui.pinComposerLines.rounded()) }

    /// The field's height at `ui.pinComposerLines` lines, the tallest it grows.
    var tallestField: CGFloat {
        guard let font = field.font else { return lineHeight }
        return lineHeight + (composerLines - 1) * NSLayoutManager().defaultLineHeight(for: font)
    }

    /// The field's words as they wrap at its width, up to `ui.pinComposerLines` lines, past which the
    /// field scrolls. While the field is edited its words are the field editor's, which the field's
    /// own size does not follow.
    var wrappedHeight: CGFloat {
        let lines = composerLines
        guard let font = field.font else { return lineHeight }
        let line = NSLayoutManager().defaultLineHeight(for: font)
        let wrapped: CGFloat
        if let editor = field.currentEditor() as? NSTextView, let layout = editor.layoutManager, let container = editor.textContainer {
            layout.ensureLayout(for: container)
            wrapped = layout.usedRect(for: container).height
        } else if let cell = field.cell {
            wrapped = cell.cellSize(forBounds: NSRect(x: 0, y: 0, width: Self.fieldWidth(indent: composerIndent), height: .greatestFiniteMagnitude)).height
                - (lineHeight - line)
        } else {
            wrapped = line
        }
        let extraLines = min(max(0, ((wrapped - line) / line).rounded()), lines - 1)
        return lineHeight + extraLines * line
    }

    /// "Reply to reopen" on a resolved pin, "Comment" on a new one, and "Reply" on one with comments.
    /// On a draft pin it adds the tag that sends a comment now, as "Comment, or @Claude to send now".
    /// The field editor takes a new placeholder only while the field is empty, so a pin resolved or
    /// reopened while the field holds words changes it once the field is empty again. The old words
    /// fade out over the new.
    func showPlaceholder(resolved: Bool, over duration: Double) {
        let start = (shown?.comments.isEmpty ?? true) ? "Comment" : "Reply"
        let placeholder = resolved ? "Reply to reopen" : live.tag.map { "\(start), or @\(PinLiveComments.name(of: $0)) to send now" } ?? start
        guard field.stringValue.isEmpty, field.placeholderAttributedString?.string != placeholder else { return }
        let oneLine = NSMutableParagraphStyle()
        oneLine.lineBreakMode = .byTruncatingTail
        let attributes: [NSAttributedString.Key: Any] = [
            .font: field.font ?? Settings.shared.data.ui.pinWordsFont, .foregroundColor: NSColor.secondaryLabelColor,
            .paragraphStyle: oneLine,
        ]
        if let old = field.placeholderAttributedString { PopoverFade.fadeOut(old, like: field, over: duration) }
        field.placeholderAttributedString = NSAttributedString(string: placeholder, attributes: attributes)
    }

    // MARK: The composer's keys

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        let flags = NSApp.currentEvent?.modifierFlags.intersection(.deviceIndependentFlagsMask) ?? []
        switch selector {
        case #selector(NSResponder.insertNewline(_:)):
            if flags.contains(.command) { send(.finish) } else if !flags.isDisjoint(with: [.shift, .option]) {
                textView.insertNewlineIgnoringFieldEditor(nil)
            } else { send(.post) }
            return true
        case #selector(NSResponder.insertNewlineIgnoringFieldEditor(_:)), #selector(NSResponder.insertLineBreak(_:)):
            textView.insertNewlineIgnoringFieldEditor(nil)
            return true
        case #selector(NSResponder.cancelOperation(_:)):
            send(.close)
            return true
        default:
            return false
        }
    }

    func controlTextDidChange(_ notification: Notification) {
        send(.changed(field.stringValue))
        let duration = Settings.shared.motionUI.pinPopoverDuration
        showPostable(over: duration)
        fit(over: duration)
    }
}

/// The composer's field, which keeps where its caret was when its editing ended. Its words are
/// edited in a field editor of its own (`ComposerEditor`).
final class ComposerField: NSTextField {
    var endedSelection: NSRange?
    let editor = ComposerEditor()

    override class var cellClass: AnyClass? {
        get { ComposerFieldCell.self }
        set {}
    }

    override func textDidEndEditing(_ notification: Notification) {
        endedSelection = (notification.object as? NSTextView)?.selectedRange()
        super.textDidEndEditing(notification)
    }
}

private final class ComposerFieldCell: NSTextFieldCell {
    override func fieldEditor(for controlView: NSView) -> NSTextView? {
        (controlView as? ComposerField)?.editor ?? super.fieldEditor(for: controlView)
    }
}

/// The composer's field editor. The field grows over `ui.pinFieldGrowDuration` after its words wrap, so
/// for those frames its words are taller than the field. AppKit's field editor scrolls to the caret's
/// line then, and its clip view scrolls back as the field grows, so the words jump up a line and fall
/// back. This one leaves the words still while the field grows to show them all, and scrolls to the
/// caret once they are taller than the field grows.
final class ComposerEditor: NSTextView {
    /// The tallest the field grows to show its words, past which they scroll.
    var tallest: CGFloat = 0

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
}

/// The field's capsule round the field and its post button, filled so it reads as a place to type. A
/// press on it outside the field puts the caret in the field.
final class ComposerCapsule: NSView {
    var press: (() -> Void)?

    /// Its corners are `radius` round, a one-line capsule's, however many lines it grows to.
    init(radius: CGFloat) {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = radius
        layer?.cornerCurve = .continuous
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override var wantsUpdateLayer: Bool { true }

    /// The system's fill for an input field, resolved in plain Aqua or Dark Aqua. The popover's content
    /// has a vibrant appearance, in which the system fills resolve opaque, for drawing with vibrancy.
    /// A layer's colour draws without it, so it would show as a solid grey or near-black bar.
    override func updateLayer() {
        let plain = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]).flatMap(NSAppearance.init(named:)) ?? effectiveAppearance
        plain.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = NSColor.tertiarySystemFill.cgColor
        }
    }

    override func mouseDown(with event: NSEvent) { press?() }
}
