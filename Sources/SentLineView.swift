import AppKit

/// The quiet line above a picture whose message was sent: the session's logo, "Sent to Ledger · 3 min
/// ago", and the words, cut to the room there is. A press puts the words back in the message field.
/// With earlier sends, "2 earlier" after it lists them. `AgentTitleView` holds it and gives it its
/// place, and `AnnotationController+Sent` its words, once the picture has landed.
@MainActor
final class SentLineView: NSView {
    let line = PressArea(), earlier = PressArea()
    private let logo = NSImageView()
    private let heading = SentLineView.label(), words = SentLineView.label(), count = SentLineView.label()
    private(set) var sent: [SentMessage] = []
    private(set) var headings: [String] = []
    private var ui = UITweaks()
    /// The line shows less than was sent, so pointing at it shows the rest (`SentWordsCard`).
    private(set) var isCut = false
    private(set) var visible = false

    /// How far the area under the pointer reaches past the words, on each side.
    static let reach = CGSize(width: 8, height: 4)
    private static let gap: CGFloat = 7
    /// The least of the words worth showing. A line with less room says less about the send first.
    private static let leastWords: CGFloat = 110

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        alphaValue = 0
        logo.imageScaling = .scaleProportionallyUpOrDown
        for view in [logo, heading, words] { line.addSubview(view); view.setAccessibilityElement(false) }
        earlier.addSubview(count)
        count.setAccessibilityElement(false)
        addSubview(line)
        addSubview(earlier)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    /// The part of the line a press at `point`, in this view's coordinates, is for.
    func area(at point: NSPoint) -> PressArea? {
        guard visible else { return nil }
        return [line, earlier].first { !$0.isHidden && $0.frame.contains(point) && $0.takesPress() }
    }

    func clear() {
        sent = []
        headings = []
        show(false, duration: 0)
    }

    /// Answers false when the line already says this.
    @discardableResult
    func set(_ sent: [SentMessage], now: Date, ui: UITweaks) -> Bool {
        let headings = sent.first.map { Self.sayings($0, now: now) } ?? []
        guard sent != self.sent || headings != self.headings || ui != self.ui else { return false }
        (self.sent, self.headings, self.ui) = (sent, headings, ui)
        guard let newest = sent.first else { return true }
        logo.image = Agent.logo(for: newest.client.rawValue) ?? NSImage(systemSymbolName: Agent.fallbackSymbol, accessibilityDescription: nil)
        logo.contentTintColor = .secondaryLabelColor
        words.attributedStringValue = Self.text(newest.words ?? "", Self.wordsFont(ui), .labelColor)
        count.attributedStringValue = Self.text("\(sent.count - 1) earlier", Self.headingFont(ui), .secondaryLabelColor)
        line.setAccessibilityLabel(newest.words.map { "Put back: \($0)" } ?? headings[0])
        line.setAccessibilityHelp(newest.words == nil ? nil : headings[0])
        earlier.setAccessibilityLabel(sent.count == 2 ? "1 earlier message" : "\(sent.count - 1) earlier messages")
        return true
    }

    /// Whether the line still says the send's age as it is at `now`.
    func says(at now: Date) -> Bool { sent.first.map { Self.sayings($0, now: now) } ?? [] == headings }

    /// What the line may say about the send, the fullest first.
    private static func sayings(_ sent: SentMessage, now: Date) -> [String] {
        var short = sent
        short.comments = 0
        return [sent.heading(now: now), short.heading(now: now), sent.age(now: now)]
    }

    /// Lays the line out in `room`, in the superview's coordinates: against its right edge with
    /// `trailing`, else its left. The view reaches past the words by `reach`.
    func place(in room: NSRect, trailing: Bool) {
        guard let newest = sent.first else { return frame = room }
        let logoWidth = ui.agentSenderLogoSize + ui.agentSenderLogoGap
        let countWidth = sent.count > 1 ? Self.width(count) : 0
        let countRoom = countWidth > 0 ? countWidth + 2 * Self.reach.width : 0
        let wordsWidth = newest.words == nil ? 0 : Self.width(words)
        func wordsRoom(_ heading: CGFloat) -> CGFloat { room.width - logoWidth - heading - countRoom - (wordsWidth > 0 ? Self.gap : 0) }
        var said = headings[0], headingWidth: CGFloat = 0
        for heading in headings {
            said = heading
            headingWidth = Self.width(heading, Self.headingFont(ui))
            if wordsRoom(headingWidth) >= min(wordsWidth, Self.leastWords) { break }
        }
        headingWidth = min(headingWidth, max(1, room.width - logoWidth - countRoom))
        heading.attributedStringValue = Self.text(said, Self.headingFont(ui), .secondaryLabelColor)
        let shown = min(wordsWidth, max(0, wordsRoom(headingWidth)))
        isCut = shown < wordsWidth || said != headings[0]
        let lineWidth = logoWidth + headingWidth + (shown > 0 ? Self.gap + shown : 0)
        let width = lineWidth + countRoom
        frame = NSRect(x: (trailing ? room.maxX - width : room.minX) - Self.reach.width, y: room.minY - Self.reach.height,
                       width: width + 2 * Self.reach.width, height: room.height + 2 * Self.reach.height)
        line.frame = NSRect(x: 0, y: 0, width: lineWidth + 2 * Self.reach.width, height: frame.height)
        earlier.isHidden = countWidth == 0
        earlier.frame = NSRect(x: line.frame.maxX, y: 0, width: countRoom, height: frame.height)
        let left = Self.reach.width
        logo.frame = NSRect(x: left, y: (frame.height - ui.agentSenderLogoSize) / 2, width: ui.agentSenderLogoSize, height: ui.agentSenderLogoSize)
        Self.put(heading, x: left + logoWidth, width: headingWidth, height: frame.height)
        words.isHidden = shown == 0
        Self.put(words, x: left + logoWidth + headingWidth + Self.gap, width: shown, height: frame.height)
        Self.put(count, x: Self.reach.width, width: countWidth, height: frame.height)
    }

    func show(_ shown: Bool, duration: Double, then done: (() -> Void)? = nil) {
        let target: CGFloat = shown && !sent.isEmpty ? 1 : 0
        visible = target == 1
        guard duration > 0 else { fade.set(target); done?(); return }
        fade.animate(to: target, duration: duration, completion: done)
    }

    private lazy var fade = Tween(initial: 0) { [weak self] alpha in self?.alphaValue = alpha }

    // MARK: Measuring

    /// The line's height without its reach, the same whatever it says, so the editor keeps room for it
    /// before it has read what was sent.
    static func height(_ ui: UITweaks) -> CGFloat {
        let font = headingFont(ui)
        return max(ceil(font.ascender - font.descender + font.leading), ui.agentSenderLogoSize)
    }

    static func headingFont(_ ui: UITweaks) -> NSFont { .systemFont(ofSize: ui.agentSenderSize, weight: .medium) }
    static func wordsFont(_ ui: UITweaks) -> NSFont { .systemFont(ofSize: ui.agentSenderSize) }

    private static func put(_ field: NSTextField, x: CGFloat, width: CGFloat, height: CGFloat) {
        let line = ceil(field.cell?.cellSize.height ?? 0)
        field.frame = NSRect(x: x, y: ((height - line) / 2).rounded(), width: width, height: line)
    }

    private static func width(_ field: NSTextField) -> CGFloat { ceil(field.cell?.cellSize.width ?? 0) }

    private static let measuring = label()
    private static func width(_ string: String, _ font: NSFont) -> CGFloat {
        measuring.attributedStringValue = text(string, font, .labelColor)
        return width(measuring)
    }

    private static func label() -> NSTextField {
        let field = NSTextField(labelWithString: "")
        field.isSelectable = false
        field.lineBreakMode = .byTruncatingTail
        return field
    }

    static func text(_ string: String, _ font: NSFont, _ colour: NSColor) -> NSAttributedString {
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingTail
        return NSAttributedString(string: string, attributes: [.font: font, .foregroundColor: colour, .paragraphStyle: style])
    }
}
