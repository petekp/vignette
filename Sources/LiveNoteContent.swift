import AppKit

/// What the note's popover shows: the words, then the target, the key that asks and the trash.
@MainActor
final class NoteContent: NSView {
    let field = LiveTextField()
    let session = SessionButton()
    let trash = NoteTrash()
    private let key = NSTextField(labelWithString: "↩")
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

    override var isFlipped: Bool { true }

    init() {
        super.init(frame: CGRect(origin: .zero, size: NoteLayout.size(lines: 1)))
        NoteLayout.configure(field)
        key.font = NoteLayout.labelFont
        key.textColor = NoteLayout.quietColor
        wordKey()
        field.setAccessibilityLabel("Note")
        key.setAccessibilityElement(false)
        voiceView.isHidden = true
        for view in [field, voiceView, session, key, trash] { addSubview(view) }
        field.nextKeyView = trash
        trash.nextKeyView = field
        wantsLayer = true
        layer?.addSublayer(light)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    /// Makes the field its window's first responder. One that is already keeps its editor: AppKit would end its editing and
    /// start it again. Answers whether it was not.
    @discardableResult func focusField() -> Bool {
        guard let window else { return false }
        if let editor = field.currentEditor(), window.firstResponder === editor { return false }
        window.makeFirstResponder(field)
        return true
    }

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
        key.setFrameOrigin(CGPoint(x: keyX, y: key.frame.minY))
    }

    /// The ↩ ends at the row's edge, or at the trash, which stays there whatever the key says.
    private var keyX: CGFloat { (trash.isShown ? trashX : NoteLayout.width - NoteLayout.inset) - key.frame.width }
    /// The symbol ends where the words do, and the button round it goes on past them.
    private var trashX: CGFloat { NoteLayout.width - NoteLayout.inset + 4 - NoteTrash.size }

    /// Shows the trash while the note hangs from a pin, over `duration`.
    func showTrash(_ shown: Bool, over duration: TimeInterval) {
        guard shown != trash.isShown else { return }
        trash.show(shown, over: duration)
        layOut(over: duration)
    }

    /// How long the popover takes to grow or shrink to the words, at full motion.
    static let resize: TimeInterval = 0.2

    /// Sizes `hanging` round the words, on a spring over `duration`.
    func fit(_ hanging: HangingPopover, over duration: TimeInterval) {
        hanging.resize(to: layOut(over: duration), over: duration)
    }

    /// The words' own rect, without the field's inset.
    var wordsFrame: CGRect { field.frame.insetBy(dx: NoteLayout.fieldTextInset, dy: 0) }

    /// Sizes the field to its words, or its prompt while empty, from one line to `mostLines`, and
    /// answers its own size round them. Once it is in the popover, the popover sizes it (`fit`).
    /// The target and the ↩ move to their row over `duration`, on the spring the body's edge under them moves on.
    @discardableResult func layOut(over duration: TimeInterval = 0) -> CGSize {
        let typed = field.currentEditor()?.string ?? field.stringValue
        // Empty, the field shows its prompt, which can say why an agent cannot answer in two lines.
        let words = voiceHeight ?? NoteLayout.wordsHeight(typed.isEmpty ? prompt ?? "" : typed)
        field.frame = NoteLayout.fieldFrame(height: words)
        voiceView.frame = wordsFrame
        let rowY = NoteLayout.top + words + NoteLayout.belowWords
        key.sizeToFit()
        move(session, to: CGPoint(x: NoteLayout.inset - SessionButton.pad, y: rowY + (NoteLayout.row - SessionButton.height) / 2), over: duration)
        move(key, to: CGPoint(x: keyX, y: rowY + (NoteLayout.row - key.frame.height) / 2), over: duration)
        move(trash, to: CGPoint(x: trashX, y: rowY + (NoteLayout.row - NoteTrash.size) / 2), over: duration)
        let size = CGSize(width: NoteLayout.width, height: rowY + NoteLayout.row)
        if window == nil { setFrameSize(size) }
        return size
    }

    /// Puts `view` in its new place and adds a spring from where it was, so one still moving keeps its speed.
    private func move(_ view: NSView, to origin: CGPoint, over duration: TimeInterval) {
        let was = view.frame.origin
        view.setFrameOrigin(origin)
        guard duration > 0, was != origin, let layer = view.layer else { return }
        let spring = CASpringAnimation(keyPath: "position"), omega = Tween.omega(settling: duration)
        spring.isAdditive = true
        spring.fromValue = CGPoint(x: was.x - origin.x, y: was.y - origin.y)
        spring.toValue = CGPoint.zero
        spring.mass = 1
        spring.stiffness = omega * omega
        spring.damping = 2 * omega
        spring.duration = spring.settlingDuration
        layer.add(spring, forKey: nil)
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
    /// the key that asks and the trash fade, over `duration`.
    func settle(duration: CFTimeInterval) {
        session.settle(duration: duration)
        trash.show(false, over: duration)
        NSAnimationContext.runAnimationGroup { context in
            context.duration = duration
            key.animator().alphaValue = 0
        }
    }
}

extension NoteContent {
    /// What a comment opens with before it has words.
    struct Start {
        var prompt: String?
        var logo: NSImage?
        var target: String
    }
    var start: Start {
        get { Start(prompt: prompt, logo: session.logo, target: session.title) }
        set {
            prompt = newValue.prompt
            session.show(logo: newValue.logo, title: newValue.target)
        }
    }

    /// What the empty field says.
    private var prompt: String? {
        get { field.placeholderAttributedString?.string }
        set {
            field.placeholderAttributedString = newValue.map {
                NSAttributedString(string: $0, attributes: [.font: NoteLayout.font, .foregroundColor: MessageTextField.placeholderColor])
            }
        }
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
        guard prompt != text else { return }
        let duration = Self.promptFade * Settings.shared.motionScale
        if fading, duration > 0 {
            let fade = CATransition()
            fade.type = .fade
            fade.duration = duration
            field.wantsLayer = true
            field.layer?.add(fade, forKey: "prompt")
        }
        prompt = text
    }

    private static let promptFade: TimeInterval = 0.2
}
