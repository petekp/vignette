import AppKit

/// Where Return sends the note: the agent's logo, the project, and a chevron, since a click picks
/// another.
@MainActor
final class SessionButton: NSView {
    var onClick: (() -> Void)?
    private lazy var face = SessionControlFace { [unowned self] look in
        let label = SessionLabel(look: look)
        label.show(logo: logo, title: title)
        return label
    }
    private(set) var logo: NSImage?
    private(set) var title = ""

    static let height = NoteLayout.buttonHeight
    /// How far the logo sits inside the button's edge, in points.
    static let pad: CGFloat = 6
    private var settled = false

    init() {
        super.init(frame: CGRect(x: 0, y: 0, width: 60, height: Self.height))
        wantsLayer = true
        face.frame = bounds
        face.autoresizingMask = [.width, .height]
        addSubview(face)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    // One pop-up button to VoiceOver, named by its label, rather than a logo, a title and a chevron.
    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .popUpButton }
    override func accessibilityChildren() -> [Any]? { [] }
    override func accessibilityPerformPress() -> Bool {
        guard !settled, let onClick else { return false }
        onClick()
        return true
    }

    /// Shows `title` after `image`, and fits itself round them.
    func show(logo image: NSImage?, title: String) {
        guard image !== logo || title != self.title else { return }
        (logo, self.title) = (image, title)
        setFrameSize(CGSize(width: SessionLabel.width(of: title), height: Self.height))
        for case let label as SessionLabel in face.copies { label.show(logo: image, title: title) }
    }

    /// Sent: it settles into a name, as the conversation's row shows it, over `duration`. Its
    /// chevron fades and its name greys; it takes no more clicks.
    func settle(duration: CFTimeInterval) {
        guard !settled else { return }
        settled = true
        face.set(hovered: false)
        (face.rest as? SessionLabel)?.settle(duration: duration)
    }

    private func set(hovered: Bool) {
        guard !settled else { return }
        face.set(hovered: hovered)
    }

    /// Call it with true just before the list's event loop and with false after it.
    func showMenu(open: Bool) {
        guard !settled else { return }
        face.showMenu(open: open)
        // The list takes the pointer's moves while it is open.
        if !open, let window { set(hovered: bounds.contains(convert(window.mouseLocationOutsideOfEventStream, from: nil))) }
    }

    override func mouseEntered(with event: NSEvent) { set(hovered: true) }
    override func mouseExited(with event: NSEvent) { set(hovered: false) }

    /// A press anywhere on it is its own, not its label's or its logo's.
    override func hitTest(_ point: NSPoint) -> NSView? { !settled && frame.contains(point) ? self : nil }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    /// The list opens a turn after the press: opened inside it, the menu closed at once (measured).
    override func mouseDown(with event: NSEvent) {
        DispatchQueue.main.async { [weak self] in self?.onClick?() }
    }
}

/// One copy of the button's logo, name and chevron (`SessionControlFace`).
private final class SessionLabel: NSView {
    private let look: SessionControlFace.Look
    private let logo = NSImageView()
    private let name = NSTextField(labelWithString: "")
    private let chevron = NSImageView()
    private static let chevronWidth: CGFloat = 8

    init(look: SessionControlFace.Look) {
        self.look = look
        super.init(frame: .zero)
        logo.imageScaling = .scaleProportionallyUpOrDown
        logo.isHidden = look == .lit
        name.font = NoteLayout.labelFont
        name.textColor = look.name
        name.lineBreakMode = .byTruncatingMiddle
        name.maximumNumberOfLines = 1
        chevron.image = NSImage(systemSymbolName: "chevron.down", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 8, weight: .bold))
        chevron.contentTintColor = look.chevron
        for view in [logo, name, chevron] { addSubview(view) }
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    private static let nameX = SessionButton.pad + NoteLayout.logoSize + NoteLayout.gap

    static func width(of title: String) -> CGFloat {
        nameX + NoteLayout.labelWidth(title, upTo: NoteLayout.longestTarget) + NoteLayout.gap + chevronWidth + SessionButton.pad
    }

    func show(logo image: NSImage?, title: String) {
        if look == .shade {
            let silhouette = image?.copy() as? NSImage
            silhouette?.isTemplate = true
            logo.image = silhouette
            logo.contentTintColor = .black
        } else {
            logo.image = image
        }
        name.stringValue = title
        let height = SessionButton.height, words = NoteLayout.labelWidth(title, upTo: NoteLayout.longestTarget), line = ceil(name.intrinsicContentSize.height)
        logo.frame = CGRect(x: SessionButton.pad, y: (height - NoteLayout.logoSize) / 2, width: NoteLayout.logoSize, height: NoteLayout.logoSize)
        name.frame = CGRect(x: Self.nameX, y: (height - line) / 2, width: words, height: line)
        let chevronHeight = chevron.image?.size.height ?? 0, drawnHeight = chevron.image?.alignmentRect.height ?? 0
        chevron.frame = CGRect(x: Self.nameX + words + NoteLayout.gap, y: (height - drawnHeight) / 2, width: Self.chevronWidth, height: chevronHeight)
    }

    func settle(duration: CFTimeInterval) {
        NSAnimationContext.runAnimationGroup { context in
            context.duration = duration
            chevron.animator().alphaValue = 0
        }
        if duration > 0 {
            name.wantsLayer = true
            let fade = CATransition()
            fade.type = .fade
            fade.duration = duration
            name.layer?.add(fade, forKey: "settle")
        }
        name.textColor = NoteLayout.quietColor
    }
}
