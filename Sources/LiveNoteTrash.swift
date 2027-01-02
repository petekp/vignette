import AppKit

/// The trash in the note's row: one press takes the unsent comment off the screen with its words, and Undo brings it back
/// (`LiveInk.deleteOpenComment`). Shown while the note hangs from a pin, until the comment is sent.
///
/// Tab in the field goes to the next target, so Control-Tab is the key that reaches it, with keyboard navigation on.
@MainActor
final class NoteTrash: NSButton {
    var onPress: (() -> Void)?
    private(set) var isShown = false
    /// Where the pointer was on the screen as the button last came to its place, and when, in seconds of system uptime.
    private var cameToPlace: (pointer: CGPoint, at: TimeInterval)?
    private var hovered = false

    static let size = NoteLayout.buttonHeight
    private static let hoverFade: TimeInterval = 0.12
    private static let words = "Delete comment"
    /// How far the pointer has to move, in points, before a press counts.
    private static let steadyHand: CGFloat = 4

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

    /// The note came up, or moved to another pin.
    func cameUp() { cameToPlace = (LiveInkTap.pointer, ProcessInfo.processInfo.systemUptime) }

    /// The note changed sides or moved with its window, which can bring the button under a pointer that rests.
    @objc private func placeChanged() {
        if !hovered { cameUp() }
    }

    /// The note grows and shrinks inside its window, which takes the row along.
    override func setFrameOrigin(_ origin: NSPoint) {
        let moves = origin != frame.origin
        super.setFrameOrigin(origin)
        if moves { placeChanged() }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        let center = NotificationCenter.default
        for change in [NSWindow.didMoveNotification, NSWindow.didResizeNotification] {
            center.removeObserver(self, name: change, object: nil)
            if let window { center.addObserver(self, selector: #selector(placeChanged), name: change, object: window) }
        }
    }

    private func fade(over duration: TimeInterval) {
        let isFocused = window?.firstResponder === self
        NSAnimationContext.runAnimationGroup { context in
            context.duration = duration
            animator().alphaValue = !isShown ? 0 : hovered || isFocused ? 1 : NoteLayout.quietStrength(in: effectiveAppearance)
        }
    }

    private func fadeForHand() { fade(over: Self.hoverFade * Settings.shared.motionScale) }

    /// Whether a press was meant for it. One made before it came here was not. For as long as a double click takes after that,
    /// neither is one where the pointer already was, nor the second of a double click.
    private func counts(_ press: NSEvent) -> Bool {
        // A press that another program made can carry no time.
        let time = press.timestamp > 0 ? press.timestamp : ProcessInfo.processInfo.systemUptime
        guard let cameToPlace, time < cameToPlace.at + NSEvent.doubleClickInterval else { return true }
        let point = window?.convertPoint(toScreen: press.locationInWindow) ?? .zero
        let hasMoved = hypot(point.x - cameToPlace.pointer.x, point.y - cameToPlace.pointer.y) >= Self.steadyHand
        return time >= cameToPlace.at && press.clickCount < 2 && hasMoved
    }

    @objc private func pressed() {
        if isShown { onPress?() }
    }

    /// The note is about to close. After a click on the trash, the second of a double click would go to the app under it.
    func takeSecondClick() {
        guard let window, NSApp.currentEvent?.type == .leftMouseUp else { return }
        SecondClickPanel.stand(at: window.convertToScreen(convert(bounds, to: nil)), over: window)
    }

    override func mouseDown(with event: NSEvent) {
        if counts(event) { super.mouseDown(with: event) }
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

    /// How long the second press of a deletion that no Undo takes back may come after the first, in seconds.
    private static let secondPressWithin: TimeInterval = 5

    /// The open comment goes with its words, as one step of Undo.
    func deleteOpenComment() {
        guard let open = pins.open, notePlace?.anchor == open, mayDelete(open) else { return }
        endDrag()
        keepWords()
        recordChanges()
        rememberDeletedOwedWords()
        guard let gone = pins.removeOpen() else { return }
        heldKey.swallow(LiveHeldKey.space)
        stopListeningInField()
        note?.content.trash.takeSecondClick()
        closeNote()
        drop([gone])
        recordChanges()
        Log.write("[live-ink] comment deleted pin=\(gone.number)")
    }

    /// While the key of Undo is not Vignette's, nothing brings a deleted comment back: the first press only says so. A double or
    /// triple click is one press, and so is a key held down.
    private func mayDelete(_ id: Mark.ID) -> Bool {
        guard !Self.undoKeyIsFree else { return true }
        let now = ProcessInfo.processInfo.systemUptime, event = NSApp.currentEvent
        if event?.type == .keyDown, event?.isARepeat == true { return false }
        if event?.type == .leftMouseUp, let event, event.clickCount > 1 { return false }
        if let first = undo.firstPress, first.pin == id, now < first.at + Self.secondPressWithin {
            let isSecondPress = now >= first.at + NSEvent.doubleClickInterval
            if isSecondPress { undo.firstPress = nil }
            return isSecondPress
        }
        undo.firstPress = (id, now)
        guard let window = note?.content.window else { return false }
        NSAccessibility.post(element: window, notification: .announcementRequested,
                             userInfo: [.announcement: "Press again to delete this comment", .priority: NSAccessibilityPriorityLevel.high.rawValue])
        return false
    }
}
