import AppKit

/// The note's field, blended with the popover's glass as a label is. AppKit leaves an editable field
/// out of vibrancy, so its placeholder draws as a flat grey that turns muddy over a light window.
final class VibrantField: LiveTextField {
    override var allowsVibrancy: Bool { true }
}

/// The ↩, blended with the glass as the target's name beside it is. AppKit draws it flat, too dark a grey for a dark popover.
final class ReturnSign: NSTextField {
    override var allowsVibrancy: Bool { effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua }
}

/// What the note's popover shows: the words, then the target and the key that asks.
@MainActor
final class NoteContent: NSView {
    let field = VibrantField()
    let session = SessionButton()
    private let key = ReturnSign(labelWithString: "↩")
    /// What Return does now, which the key says.
    var returnDoes: LivePins.Button = .plain {
        didSet { if returnDoes != oldValue { wordKey() } }
    }
    var onCommandReturn: (() -> Void)?
    var onCommandW: (() -> Void)?
    let light = RimLight()
    /// The waveform caret, over the words while live ink listens (`NoteVoice`).
    let voiceView = VoiceCaretView()
    /// While live ink listens, the height of the words shown so far, which the field takes in place of
    /// its words' own: words still to show never grow the note.
    var voiceHeight: CGFloat?
    /// The popover's height, which springs to the words' as they change (`fit`).
    private var height: Tween?

    override var isFlipped: Bool { true }

    init() {
        super.init(frame: CGRect(origin: .zero, size: NoteLayout.size(lines: 1)))
        NoteLayout.configure(field)
        key.font = NoteLayout.labelFont
        key.textColor = .secondaryLabelColor
        wordKey()
        field.setAccessibilityLabel("Note")
        key.setAccessibilityElement(false)
        voiceView.isHidden = true
        for view in [field, voiceView, session, key] { addSubview(view) }
        wantsLayer = true
        layer?.addSublayer(light)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let isCommandReturn = event.modifierFlags.intersection(.deviceIndependentFlagsMask).contains(.command) && [36, 76].contains(event.keyCode)
        // Left to the menu's Close, the popover's window would close itself, and live ink would still count the note as open.
        guard let act = isCommandReturn ? onCommandReturn : event.isCommandW ? onCommandW : nil else {
            return super.performKeyEquivalent(with: event)
        }
        if !event.isARepeat { act() }
        return true
    }

    private func wordKey() {
        (key.stringValue, key.toolTip) = switch returnDoes {
        case .plain: ("↩", "Return asks")
        case .next: ("Next ↩", "Return goes to the next pin")
        case .send(let count): ("Send \(count) ↩", "Return sends every pin")
        }
        key.sizeToFit()
        key.setFrameOrigin(CGPoint(x: NoteLayout.width - NoteLayout.inset - key.frame.width, y: key.frame.minY))
    }

    /// How long the popover takes to grow or shrink to the words, at full motion.
    static let resize: TimeInterval = 0.2

    /// Sizes `popover` round the words, on a spring over `duration`. With NSPopover's own `animates`
    /// on, a change of `contentSize` still steps the window from one height to the next.
    func fit(_ popover: NSPopover, over duration: TimeInterval) {
        let size = layOut(over: duration)
        let spring = height ?? Tween(initial: popover.contentSize.height) { [weak popover] in
            popover?.contentSize = CGSize(width: NoteLayout.width, height: $0)
        }
        height = spring
        spring.animate(to: size.height, duration: duration)
    }

    /// The words' own rect, without the field's inset.
    var wordsFrame: CGRect { field.frame.insetBy(dx: NoteLayout.fieldTextInset, dy: 0) }

    /// Sizes the field to its words, or its prompt while empty, from one line to `mostLines`, and
    /// answers its own size round them. Once it is in the popover, the popover sizes it (`fit`): a
    /// view that sets its own frame resizes the popover's window at once.
    /// The target and the ↩ move to their row over `duration`, as `fit` springs the height under them.
    @discardableResult func layOut(over duration: TimeInterval = 0) -> CGSize {
        let typed = field.currentEditor()?.string ?? field.stringValue
        // Empty, the field shows its prompt, which can say why an agent cannot answer in two lines.
        let words = voiceHeight ?? NoteLayout.wordsHeight(typed.isEmpty ? field.placeholderString ?? "" : typed)
        field.frame = NoteLayout.fieldFrame(height: words)
        voiceView.frame = wordsFrame
        let rowY = NoteLayout.top + words + NoteLayout.belowWords
        key.sizeToFit()
        let (session, key) = duration > 0 ? (self.session.animator(), self.key.animator()) : (self.session, self.key)
        NSAnimationContext.runAnimationGroup { context in
            context.duration = duration
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            session.setFrameOrigin(CGPoint(x: NoteLayout.inset - SessionButton.pad, y: rowY + (NoteLayout.row - SessionButton.height) / 2))
            key.setFrameOrigin(CGPoint(x: NoteLayout.width - NoteLayout.inset - key.frame.width, y: rowY + (NoteLayout.row - key.frame.height) / 2))
        }
        let size = CGSize(width: NoteLayout.width, height: rowY + NoteLayout.row)
        if window == nil { setFrameSize(size) }
        return size
    }

    /// Words at full strength and the ↩ shown while the note has the keys, dimmed and faded while it
    /// does not, over `duration`. While live ink listens the words show at full strength either way, and so does an empty
    /// note's prompt, which is grey already.
    func showsKeys(_ keys: Bool, duration: CFTimeInterval) {
        hasKeys = keys
        let fullStrength = keys || listening || field.stringValue.isEmpty
        NSAnimationContext.runAnimationGroup { context in
            context.duration = duration
            field.animator().alphaValue = fullStrength ? 1 : inactiveWords
            key.animator().alphaValue = keys ? 1 : 0
        }
    }

    private var hasKeys = true

    /// Live ink is listening into the note: its words show at full strength, keys or not, and the
    /// waveform shows over them. Once it stops, the words dim again if the note has no keys.
    func showsListening(_ listening: Bool, duration: CFTimeInterval) {
        guard listening != self.listening else { return }
        self.listening = listening
        if !listening { voiceHeight = nil }
        voiceView.isHidden = !listening
        showsKeys(hasKeys, duration: duration)
    }

    private(set) var listening = false

    /// How strongly the words show while the note does not have the keys. Black dimmed as far as white is
    /// reads at 2.8:1 over a white page, paler than the prompt.
    private var inactiveWords: CGFloat {
        effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? 0.55 : 0.9
    }

    /// Sent: the target settles into the row the conversation shows, a name rather than a button, and
    /// the key that asks fades, over `duration`.
    func settle(duration: CFTimeInterval) {
        session.settle(duration: duration)
        NSAnimationContext.runAnimationGroup { context in
            context.duration = duration
            key.animator().alphaValue = 0
        }
    }
}

extension NoteContent {
    /// The next field's views, made while no field opens: the first one's fonts and symbols take 10 ms.
    private static var ready: NoteContent?
    private static let refill: TimeInterval = 1

    static func makeReady() {
        if ready == nil { ready = NoteContent() }
        _ = LiveNotePopover.sessionList
    }

    /// A field's views, made ahead when they are ready. The next ones follow once this field has opened.
    static func take() -> NoteContent {
        defer { DispatchQueue.main.asyncAfter(deadline: .now() + refill) { makeReady() } }
        guard let content = ready else { return NoteContent() }
        ready = nil
        return content
    }

    static let askPlaceholder = "Ask about this"
    /// Until the first ask to a responder, the prompt says what it sees.
    static func firstAskPlaceholder(_ name: String) -> String { "Ask about this. \(name) sees each window you comment on, with its title and URL." }
    static let sendPlaceholder = "Send to session"

    /// What the empty note says. Aimed at a responder, why it cannot answer comes first, `problem`.
    /// Before the first ask to it, what it sees comes next, ahead of why speech cannot listen, since it
    /// says what leaves the Mac.
    static func prompt(to responder: LiveNotePopover.Responder?, problem: String?, speechProblem: String?) -> String {
        guard let responder else { return speechProblem ?? Self.sendPlaceholder }
        if let problem { return problem }
        if !LiveResponders.asked(responder.client) { return Self.firstAskPlaceholder(responder.name) }
        return speechProblem ?? Self.askPlaceholder
    }

    /// Shows `text` as the empty field's prompt, cross-fading from the one before when `fading`.
    func showPrompt(_ text: String, fading: Bool) {
        guard field.placeholderString != text else { return }
        let duration = Self.promptFade * Settings.shared.motionScale
        if fading, duration > 0 {
            let fade = CATransition()
            fade.type = .fade
            fade.duration = duration
            field.wantsLayer = true
            field.layer?.add(fade, forKey: "prompt")
        }
        field.placeholderString = text
    }

    private static let promptFade: TimeInterval = 0.2
}
