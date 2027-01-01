import AppKit

/// The trash in the note's row: one press takes the unsent comment off the screen with its words, and Undo brings it back
/// (`LiveInk.deleteOpenComment`). Shown while the note hangs from a pin, until the comment is sent.
///
/// Tab in the field goes to the next target, so Control-Tab is the key that reaches it, with keyboard navigation on.
@MainActor
final class NoteTrash: NSButton {
    var onPress: (() -> Void)?
    private(set) var isShown = false
    /// Where the pointer was as the note came up, until it leaves the button: a press there was meant for what the note came up over.
    private var restingPointer: CGPoint?
    private var hovered = false

    static let size = NoteLayout.buttonHeight
    private static let hoverFade: TimeInterval = 0.12
    private static let words = "Delete comment"
    /// How far the pointer has to move, in points, before a press counts.
    static let steadyHand: CGFloat = 4

    init() {
        super.init(frame: CGRect(x: 0, y: 0, width: Self.size, height: Self.size))
        isBordered = false
        // As high as the ↩ beside it, with lines as thick.
        image = NoteLayout.icon("trash", size: 10.5, weight: .semibold, describedAs: Self.words)
        contentTintColor = NoteLayout.wordsColor
        toolTip = Self.words
        setAccessibilityLabel(Self.words)
        wantsLayer = true
        alphaValue = 0
        setAccessibilityElement(false)
        target = self
        action = #selector(pressed)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    /// From the button's edge to its symbol.
    var room: CGFloat { (Self.size - NoteLayout.iconWidth(image)) / 2 }

    func show(_ shown: Bool, over duration: TimeInterval) {
        guard shown != isShown else { return }
        isShown = shown
        setAccessibilityElement(shown)
        fade(over: duration)
    }

    /// The note came up, or moved to another pin, with the pointer at `point` on the screen.
    func cameUp(under point: CGPoint) { restingPointer = point }

    private func fade(over duration: TimeInterval) {
        let isFocused = window?.firstResponder === self
        NSAnimationContext.runAnimationGroup { context in
            context.duration = duration
            animator().alphaValue = !isShown ? 0 : hovered || isFocused ? 1 : NoteLayout.quietStrength(in: effectiveAppearance)
        }
    }

    private func fadeForHand() { fade(over: Self.hoverFade * Settings.shared.motionScale) }

    /// Whether a press at `point` on the screen was meant for it, and is not the second of a double click on what it came up over.
    func counts(_ point: CGPoint, clicks: Int) -> Bool {
        let rested = restingPointer.map { hypot(point.x - $0.x, point.y - $0.y) < Self.steadyHand } ?? false
        return clicks < 2 && !rested
    }

    @objc private func pressed() {
        if isShown { onPress?() }
    }

    override func mouseDown(with event: NSEvent) {
        if counts(NSEvent.mouseLocation, clicks: event.clickCount) { super.mouseDown(with: event) }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        fade(over: 0)
    }

    override func mouseEntered(with event: NSEvent) {
        hovered = true
        fadeForHand()
    }

    override func mouseExited(with event: NSEvent) {
        hovered = false
        restingPointer = nil
        fadeForHand()
    }

    override func hitTest(_ point: NSPoint) -> NSView? { isShown && frame.contains(point) ? self : nil }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var canBecomeKeyView: Bool { isShown && super.canBecomeKeyView }

    override func becomeFirstResponder() -> Bool {
        defer { DispatchQueue.main.async { [weak self] in self?.fadeForHand() } }
        return super.becomeFirstResponder()
    }

    override func resignFirstResponder() -> Bool {
        defer { DispatchQueue.main.async { [weak self] in self?.fadeForHand() } }
        return super.resignFirstResponder()
    }
}

extension LiveInk {
    func followTrash(of panel: LiveNotePopover) {
        panel.content.trash.onPress = { [weak self] in self?.deleteOpenComment() }
    }

    /// The open comment goes with its words, as one step of Undo.
    func deleteOpenComment() {
        guard let open = pins.open, notePlace?.anchor == open else { return }
        endDrag()
        keepWords()
        recordChanges()
        guard let gone = pins.removeOpen() else { return }
        stopListeningInField()
        closeNote()
        drop([gone])
        Log.write("[live-ink] comment deleted pin=\(gone.number)")
    }
}
