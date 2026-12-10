import AppKit

/// The composer's field, which keeps where its caret was when its editing ended.
final class ComposerField: NSTextField {
    var endedSelection: NSRange?

    override func textDidEndEditing(_ notification: Notification) {
        endedSelection = (notification.object as? NSTextView)?.selectedRange()
        super.textDidEndEditing(notification)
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

/// The popover's view, which takes its Command keys as key equivalents: Cmd+Return, which may never
/// reach the field as a new line, and the editor's zoom keys, which the field has no use for.
class CommandKeyView: NSView {
    var commandReturn: (() -> Void)?
    var zoom: ((EditorCore.ZoomRequest) -> Void)?

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        guard flags.contains(.command) else { return super.performKeyEquivalent(with: event) }
        if [36, 76].contains(event.keyCode), let commandReturn {
            commandReturn()
            return true
        }
        if let zoom, case .character(let character)? = EditorCore.Key(keyCode: event.keyCode, characters: event.charactersIgnoringModifiers),
           let request = EditorCore.zoomRequest(for: character) {
            zoom(request)
            return true
        }
        return super.performKeyEquivalent(with: event)
    }
}

/// A comment in the popover, which a click edits. A trash button at its trailing edge, shown while
/// the pointer is on the comment, deletes it, as Delete Comment in its contextual menu, the Delete key
/// on it and VoiceOver's Delete comment action do. On the pin's first comment a ✓ before the trash
/// resolves the pin, shown with the trash, or reopens it, shown always (`ResolveAction`). The
/// buttons fade in and out and stay in the accessibility tree while they are clear. With Full
/// Keyboard Access on, Tab reaches the comment and Space or Return edits it, as a button.
final class CommentRow: NSView {
    var press: (() -> Void)?
    var delete: (() -> Void)?
    /// The ✓, pressed.
    var resolve: (() -> Void)?
    /// Who wrote the comment, as its name says: a row whose writer changed is made again.
    let author: String
    private let trash = RowButton()
    private let check = RowButton()
    private let words: NSTextField
    /// Sending, queued, unconfirmed or failed, after the time.
    private let status = NSTextField(labelWithString: "")
    /// Why a delivery is queued, unconfirmed or failed, on its own row under the words, after a clock
    /// while the line is queued.
    private let note = NSTextField(wrappingLabelWithString: "")
    private let noteClock = NSImageView()
    private lazy var wordsAtBottom = words.bottomAnchor.constraint(equalTo: bottomAnchor)
    private lazy var noteAtBottom = note.bottomAnchor.constraint(equalTo: bottomAnchor)
    private lazy var noteAtName = note.leadingAnchor.constraint(equalTo: noteClock.leadingAnchor)
    private lazy var noteAfterClock = note.leadingAnchor.constraint(equalTo: noteClock.trailingAnchor, constant: noteClockGap)
    private let noteClockGap: CGFloat
    private let deleteSize: CGFloat
    private var action: ResolveAction?
    private var pointerInside = false
    /// Shows the trash, and an open pin's ✓, as if the pointer were on the comment: the Comments lab's
    /// comment under the pointer.
    var holdsButtons = false {
        didSet { showButtons(over: 0) }
    }
    private var fade: Double { Settings.shared.motionUI.pinPopoverDuration }
    /// The buttons' opacity while the pointer and the focus are elsewhere.
    private var restOpacity: CGFloat { min(max(Settings.shared.data.ui.pinButtonRestOpacity, 0), 1) }

    /// The avatar, the name, the time, the status and the buttons share the top line, and the words,
    /// then any note, start under the name's left edge, so the avatar's column holds only avatars.
    init(author: String, avatar: NSImageView, name: NSTextField, time: NSTextField, words: NSTextField, width: CGFloat,
         avatarSize: CGFloat, deleteSize: CGFloat, gaps: (name: CGFloat, time: CGFloat, words: CGFloat, trash: CGFloat)) {
        self.author = author
        self.words = words
        self.deleteSize = deleteSize
        noteClockGap = gaps.name
        super.init(frame: .zero)
        for (button, symbol, help, action) in [(trash, "trash", "Delete comment", #selector(deletePressed)),
                                               (check, "checkmark.circle", ResolveAction.resolve(replying: false).help, #selector(checkPressed))] {
            button.isBordered = false
            button.image = Self.symbol(symbol, size: deleteSize, accessibility: help)
            button.imageScaling = .scaleProportionallyDown
            button.contentTintColor = .secondaryLabelColor
            button.toolTip = help
            button.target = self
            button.action = action
            button.focusChanged = { [weak self] in self?.focusChanged() }
            button.alphaValue = restOpacity
        }
        check.isHidden = true
        status.font = time.font
        status.textColor = Settings.shared.data.ui.pinDetailColor
        status.lineBreakMode = .byTruncatingTail
        let detailFont = Settings.shared.data.ui.pinDetailFont, detailColor = Settings.shared.data.ui.pinDetailColor
        note.font = detailFont
        note.textColor = detailColor
        note.isSelectable = false
        note.preferredMaxLayoutWidth = words.preferredMaxLayoutWidth
        note.isHidden = true
        noteClock.image = NSImage(systemSymbolName: "clock", accessibilityDescription: nil)?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: detailFont.pointSize, weight: .regular))
        noteClock.contentTintColor = detailColor
        noteClock.setAccessibilityElement(false)
        noteClock.isHidden = true
        let noteLineHeight = NSLayoutManager().defaultLineHeight(for: detailFont)
        for view in [avatar, name, time, status, words, note, noteClock, check, trash] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        name.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        time.setContentCompressionResistancePriority(.defaultLow - 1, for: .horizontal)
        status.setContentCompressionResistancePriority(.defaultLow - 2, for: .horizontal)
        for constraint in [widthAnchor.constraint(equalToConstant: width),
                           avatar.leadingAnchor.constraint(equalTo: leadingAnchor), avatar.topAnchor.constraint(equalTo: topAnchor),
                           avatar.widthAnchor.constraint(equalToConstant: avatarSize), avatar.heightAnchor.constraint(equalToConstant: avatarSize),
                           avatar.bottomAnchor.constraint(lessThanOrEqualTo: bottomAnchor),
                           name.leadingAnchor.constraint(equalTo: avatar.trailingAnchor, constant: gaps.name),
                           name.centerYAnchor.constraint(equalTo: avatar.centerYAnchor),
                           time.leadingAnchor.constraint(equalTo: name.trailingAnchor, constant: gaps.time),
                           time.firstBaselineAnchor.constraint(equalTo: name.firstBaselineAnchor),
                           status.leadingAnchor.constraint(equalTo: time.trailingAnchor),
                           status.firstBaselineAnchor.constraint(equalTo: name.firstBaselineAnchor),
                           status.trailingAnchor.constraint(lessThanOrEqualTo: check.leadingAnchor, constant: -gaps.trash),
                           words.leadingAnchor.constraint(equalTo: name.leadingAnchor),
                           words.topAnchor.constraint(equalTo: name.bottomAnchor, constant: gaps.words),
                           words.trailingAnchor.constraint(equalTo: trailingAnchor),
                           noteClock.leadingAnchor.constraint(equalTo: name.leadingAnchor),
                           noteClock.centerYAnchor.constraint(equalTo: note.topAnchor, constant: noteLineHeight / 2),
                           noteAtName,
                           note.topAnchor.constraint(equalTo: words.bottomAnchor, constant: Settings.shared.data.ui.pinNoteGap),
                           note.trailingAnchor.constraint(equalTo: trailingAnchor),
                           wordsAtBottom,
                           check.trailingAnchor.constraint(equalTo: trash.leadingAnchor, constant: -gaps.name),
                           check.centerYAnchor.constraint(equalTo: avatar.centerYAnchor),
                           check.widthAnchor.constraint(equalToConstant: deleteSize), check.heightAnchor.constraint(equalToConstant: deleteSize),
                           trash.trailingAnchor.constraint(equalTo: trailingAnchor), trash.centerYAnchor.constraint(equalTo: avatar.centerYAnchor),
                           trash.widthAnchor.constraint(equalToConstant: deleteSize), trash.heightAnchor.constraint(equalToConstant: deleteSize)] {
            constraint.isActive = true
        }
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityHelp("Edit this comment")
        showActions()
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    private static func symbol(_ name: String, size: CGFloat, accessibility: String) -> NSImage? {
        NSImage(systemSymbolName: name, accessibilityDescription: accessibility)?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: size * Settings.shared.data.ui.pinButtonSymbolSize, weight: .regular))
    }

    /// The comment's words in `color`, its delivery's `status` after the time and its `note` under
    /// the words, after a clock when `clock`. A change fades over `duration`.
    func show(words text: String, color: NSColor, status statusWords: String?, note noteWords: String?, clock: Bool, over duration: Double) {
        if words.stringValue != text || words.textColor != color {
            PopoverFade.change(words, over: duration) {
                words.stringValue = text
                words.textColor = color
            }
        }
        let statusText = statusWords.map { " · \($0)" } ?? ""
        if status.stringValue != statusText { PopoverFade.change(status, over: duration) { status.stringValue = statusText } }
        showNote(noteWords, clock: noteWords != nil && clock, over: duration)
    }

    /// What the comment's ✓ does, nil on every comment but the first. A change fades over `duration`.
    func show(resolve action: ResolveAction?, over duration: Double) {
        if self.action != action {
            self.action = action
            check.isHidden = action == nil
            if let action {
                check.toolTip = action.help
                check.setAccessibilityLabel(action.name)
                PopoverFade.change(check, over: duration) {
                    check.image = Self.symbol(action.symbol, size: deleteSize, accessibility: action.name)
                }
            }
            showActions()
        }
        showButtons(over: duration)
    }

    private func showNote(_ text: String?, clock: Bool, over duration: Double) {
        let shownText = note.isHidden ? nil : note.stringValue
        if clock != !noteClock.isHidden {
            if clock {
                noteClock.isHidden = false
                PopoverFade.alpha(noteClock, from: 0, to: 1, over: duration)
            } else {
                PopoverFade.fadeOut(noteClock, over: duration)
                noteClock.isHidden = true
            }
            let (off, on) = clock ? (noteAtName, noteAfterClock) : (noteAfterClock, noteAtName)
            off.isActive = false
            on.isActive = true
        }
        guard text != shownText else { return }
        if let text {
            if shownText != nil {
                PopoverFade.change(note, over: duration) { note.stringValue = text }
            } else {
                note.stringValue = text
                note.isHidden = false
                PopoverFade.alpha(note, from: 0, to: 1, over: duration)
            }
        } else {
            PopoverFade.fadeOut(note.attributedStringValue, like: note, over: duration)
            note.isHidden = true
        }
        wordsAtBottom.isActive = note.isHidden
        noteAtBottom.isActive = !note.isHidden
    }

    /// The trash, and the ✓ on an open pin, while the pointer or the keyboard focus is on the comment;
    /// the ✓ on a resolved pin always.
    private func showButtons(over duration: Double) {
        let near = holdsButtons || pointerInside || focusInside
        PopoverFade.alpha(trash, to: near ? 1 : restOpacity, over: duration)
        let checkShown = action == .reopen || (action != nil && near)
        PopoverFade.alpha(check, to: checkShown ? 1 : restOpacity, over: duration)
    }

    private func showActions() {
        var actions = [NSAccessibilityCustomAction(name: "Delete comment") { [weak self] in
            self?.delete?()
            return self?.delete != nil
        }]
        if let action {
            actions.append(NSAccessibilityCustomAction(name: action.name) { [weak self] in
                self?.resolve?()
                return self?.resolve != nil
            })
        }
        setAccessibilityCustomActions(actions)
    }

    private var focusInside: Bool {
        guard let responder = window?.firstResponder else { return false }
        return responder === self || responder === trash || responder === check
    }

    /// The window names its new first responder after the old one resigns and the new one takes it.
    private func focusChanged() {
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated { self.map { $0.showButtons(over: $0.fade) } }
        }
    }

    override func becomeFirstResponder() -> Bool {
        let took = super.becomeFirstResponder()
        focusChanged()
        return took
    }

    override func resignFirstResponder() -> Bool {
        let gave = super.resignFirstResponder()
        focusChanged()
        return gave
    }

    /// Whether the pointer is on the comment, for a row that came or moved under a pointer that stood
    /// still, which tracking areas do not report.
    func readPointer(over duration: Double? = nil) {
        guard let window else { return }
        let inside = bounds.contains(convert(window.mouseLocationOutsideOfEventStream, from: nil))
        guard inside != pointerInside else { return }
        pointerInside = inside
        showButtons(over: duration ?? fade)
    }

    /// A popover that opens under the pointer shows the buttons of the comment it is on.
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated { self?.readPointer(over: 0) }
        }
    }

    override var acceptsFirstResponder: Bool { NSApp.isFullKeyboardAccessEnabled }
    override var canBecomeKeyView: Bool { NSApp.isFullKeyboardAccessEnabled }
    override var focusRingMaskBounds: NSRect { bounds }
    override func drawFocusRingMask() { bounds.fill() }

    override func mouseEntered(with event: NSEvent) {
        pointerInside = true
        showButtons(over: fade)
    }

    override func mouseExited(with event: NSEvent) {
        pointerInside = false
        showButtons(over: fade)
    }

    override func mouseDown(with event: NSEvent) {}

    /// As a button: the press counts where it is let go inside.
    override func mouseUp(with event: NSEvent) {
        if bounds.contains(convert(event.locationInWindow, from: nil)) { press?() }
    }

    override func keyDown(with event: NSEvent) {
        if event.charactersIgnoringModifiers == " " || [36, 76].contains(event.keyCode) { press?() }
        else if [51, 117].contains(event.keyCode) { delete?() }
        else { super.keyDown(with: event) }
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let menu = NSMenu()
        menu.addItem(withTitle: "Delete Comment", action: #selector(deletePressed), keyEquivalent: "").target = self
        return menu
    }

    /// The row left the popover. Fading out it is still in the window, where the keyboard can press it.
    func clearActions() {
        press = nil
        delete = nil
        resolve = nil
    }

    @objc private func deletePressed() { delete?() }
    @objc private func checkPressed() { resolve?() }

    override func accessibilityPerformPress() -> Bool {
        press?()
        return press != nil
    }
}

/// A button on a comment's top line. Full Keyboard Access reaches it, and its comment shows its
/// buttons while it has the focus.
final class RowButton: NSButton {
    var focusChanged: (() -> Void)?

    override func becomeFirstResponder() -> Bool {
        let took = super.becomeFirstResponder()
        focusChanged?()
        return took
    }

    override func resignFirstResponder() -> Bool {
        let gave = super.resignFirstResponder()
        focusChanged?()
        return gave
    }
}

extension PinPopover {
    /// Where the words start: past the avatars' column, at the writers' names.
    static var wordsIndent: CGFloat {
        let ui = Settings.shared.data.ui
        return ui.pinAvatarSize + ui.pinNameGap
    }

    /// The line between two rows, `width` wide, from the names' left edge to its right end.
    static func separator(width: CGFloat) -> NSView {
        let line = NSBox()
        line.boxType = .separator
        line.translatesAutoresizingMaskIntoConstraints = false
        let row = NSView()
        row.addSubview(line)
        for constraint in [row.widthAnchor.constraint(equalToConstant: width),
                           line.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: wordsIndent),
                           line.trailingAnchor.constraint(equalTo: row.trailingAnchor),
                           line.topAnchor.constraint(equalTo: row.topAnchor), line.bottomAnchor.constraint(equalTo: row.bottomAnchor)] {
            constraint.isActive = true
        }
        return row
    }
}
