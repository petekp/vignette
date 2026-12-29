import AppKit

/// What an agent's file says above the image in the editor: the sender's line, the agent's logo and
/// "From <sender>" as the card's tab says it, in the secondary label colour; then the title in
/// semibold and the description under it in the same colour, fainter. A file without a title shows
/// the sender's line alone. The block is drawn straight on the editor's backdrop, the blur and its
/// dim. Its ink is white or black, whichever stands out more from that backdrop (`TitleInk`), and the
/// sender's line takes the label colour of the appearance that matches it. Its left edge
/// is where the frame's top edge comes out of its rounded corner, and it wraps at
/// `StackLayout.titleWrapWidth`. Its text keeps its size at any zoom. It lives in the annotator's
/// window beside the frame, and `AnnotationController.moveFrame` places it, so it moves with the
/// frame in the same commit. A picture that was sent has a line about it here too (`SentLineView`):
/// at the right of the sender's row where that leaves it room, else in a row of its own nearest the
/// picture. Only `AnnotationController` makes one, so nothing outside the editor
/// draws it: not a card, a rendering, a stitch or a send. The flight home carries a picture of it
/// (`picture`).
@MainActor
final class AgentTitleView: NSView {
    /// Who the file is from: the vendor whose logo the line shows, and the tab's words.
    struct Sender: Equatable {
        let agent: String
        let words: String

        static func of(_ url: URL) -> Sender? {
            Agent.of(url).map { Sender(agent: $0, words: Agent.label(for: $0, sender: Agent.sender(of: url))) }
        }
    }

    /// What the block says: nil for a file with no sender, no title and no send, which has no block.
    struct Content: Equatable {
        var sender: Sender?
        var title: AgentTitle?
        /// Keeps the sent line's room, whose words are read once the picture has landed.
        var sent = false

        var isAgents: Bool { sender != nil || title != nil }

        static func of(_ url: URL, sent: Bool) -> Content? {
            let content = Content(sender: .of(url), title: Agent.title(of: url), sent: sent)
            return content.isAgents || sent ? content : nil
        }
    }

    private let logoView = NSImageView()
    private let senderField = AgentTitleView.label(wrapping: false)
    private let titleField = AgentTitleView.label()
    private let descriptionField = AgentTitleView.label()
    let sentLine = SentLineView()
    /// The sent line shares the sender's row. Settled at the fitted frame (`fit`) and kept while the
    /// frame grows, so a zoom never moves the line to another row.
    private(set) var sentBeside = false
    private(set) var content: Content?
    private var title: AgentTitle? { content?.title }
    private(set) var ink = TitleInk.white
    private var ui = UITweaks()
    private var visible = false

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        alphaValue = 0
        logoView.imageScaling = .scaleProportionallyUpOrDown
        addSubview(logoView)
        addSubview(senderField)
        addSubview(titleField)
        addSubview(descriptionField)
        addSubview(sentLine)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    /// Only the sent line takes a press. Faded out for an image without one, the block keeps its last
    /// frame, which can sit over this image's frame.
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard visible, content?.sent == true else { return nil }
        return sentLine.area(at: sentLine.convert(point, from: superview))
    }

    func set(_ content: Content?, ui: UITweaks) {
        self.content = content
        self.ui = ui
        if content == nil {
            show(false, duration: 0)
            drawn = nil
        }
        applyText()
    }

    /// Settles the sent line's row for a block that wraps at `wrap` at the fitted frame.
    func fit(wrap: CGFloat, ui: UITweaks) {
        sentBeside = content.map { Self.sentFitsBeside($0, Self.parts(of: $0, wrap: wrap, ui: ui), wrap: wrap, ui: ui) } ?? false
    }

    func set(ink: TitleInk) {
        self.ink = ink
        applyText()
    }

    private func applyText() {
        guard content != nil else { return }
        appearance = NSAppearance(named: ink == .white ? .darkAqua : .aqua)
        let logo = content?.sender.flatMap { Agent.logo(for: $0.agent) }
        logoView.image = logo ?? NSImage(systemSymbolName: Agent.fallbackSymbol, accessibilityDescription: nil)
        logoView.contentTintColor = .secondaryLabelColor
        senderField.attributedStringValue = Self.text(content?.sender?.words, Self.senderFont(ui), .secondaryLabelColor)
        let colour = ink == .white ? NSColor.white : NSColor.black
        titleField.attributedStringValue = Self.text(title?.title, Self.titleFont(ui), colour)
        descriptionField.attributedStringValue = Self.text(title?.description, Self.descriptionFont(ui),
                                                           colour.withAlphaComponent(Self.descriptionOpacity))
    }

    private static let descriptionOpacity: CGFloat = 0.72

    /// Puts the block above `frame`, in this view's superview's coordinates: its left edge where the
    /// frame's top edge comes out of its rounded corner, its bottom `ui.agentTitleGap` above the
    /// frame's top, and its text wrapping at `wrap`.
    func place(above frame: NSRect, wrap: CGFloat, ui: UITweaks) {
        guard let content else { return }
        let parts = Self.parts(of: content, wrap: wrap, ui: ui)
        let ownRow = content.sent && !sentBeside
        let size = Self.size(of: parts, ownRow: ownRow, ui: ui)
        self.frame = NSRect(x: frame.minX + ui.annotationCornerRadius, y: frame.maxY + ui.agentTitleGap,
                            width: content.sent ? max(size.width, wrap) : size.width, height: size.height)
        logoView.isHidden = parts.sender == .zero
        senderField.isHidden = parts.sender == .zero
        titleField.isHidden = parts.title == .zero
        descriptionField.isHidden = parts.description == .zero
        var top = bounds.height
        if parts.sender != .zero {
            let line = max(parts.sender.height, ui.agentSenderLogoSize)
            top -= line
            logoView.frame = NSRect(x: 0, y: top + (line - ui.agentSenderLogoSize) / 2,
                                    width: ui.agentSenderLogoSize, height: ui.agentSenderLogoSize)
            senderField.frame = NSRect(x: ui.agentSenderLogoSize + ui.agentSenderLogoGap, y: top + (line - parts.sender.height) / 2,
                                       width: parts.sender.width, height: parts.sender.height)
            top -= ui.agentSenderGap
        }
        if parts.title != .zero {
            top -= parts.title.height
            titleField.frame = NSRect(x: 0, y: top, width: parts.title.width, height: parts.title.height)
            top -= ui.agentTitleLineGap
        }
        if parts.description != .zero {
            descriptionField.frame = NSRect(x: 0, y: top - parts.description.height,
                                            width: parts.description.width, height: parts.description.height)
        }
        guard content.sent else { return }
        // Its right end is as far in from the frame's corner as the block's left edge is.
        let right = max(1, wrap - ui.annotationCornerRadius), height = SentLineView.height(ui)
        let left = ownRow ? 0 : Self.senderWidth(parts, ui) + ui.sentLineGap
        let y = ownRow ? 0 : bounds.height - (max(parts.sender.height, ui.agentSenderLogoSize) + height) / 2
        sentLine.place(in: NSRect(x: left, y: y, width: max(1, right - left), height: height), trailing: !ownRow)
    }

    /// A later call takes over the fade.
    func show(_ shown: Bool, duration: Double) {
        let target: CGFloat = shown && content != nil ? 1 : 0
        visible = target == 1
        guard alphaValue != target, duration > 0 else { return fade.set(target) }
        fade.animate(to: target, duration: duration) { [weak self] in
            if let self, content?.sent != true { drawAhead() }
        }
    }

    private lazy var fade = Tween(initial: 0) { [weak self] alpha in self?.alphaValue = alpha }

    /// Everything the block's picture depends on.
    private struct Drawn: Equatable {
        let content: Content?, ink: TitleInk, ui: UITweaks, size: NSSize, scale: CGFloat?
        let sent: [SentMessage], sentHeadings: [String], sentFrame: NSRect, sentOpacity: CGFloat, hovered: Bool
    }

    private var drawn: (of: Drawn, image: NSImage)?

    /// Draws the picture for a flight home that comes later. It takes 4 to 5 ms, more than half a frame at 120 Hz,
    /// so it is drawn once the block has faded in and not in the turn the flight starts.
    func drawAhead() {
        guard visible, alphaValue == 1 else { return }
        _ = picture()
    }

    /// The block as drawn, at full opacity, or nil while none of it shows.
    func picture() -> NSImage? {
        guard content != nil, alphaValue > 0 else { return nil }
        let now = Drawn(content: content, ink: ink, ui: ui, size: bounds.size, scale: window?.backingScaleFactor, sent: sentLine.sent,
                        sentHeadings: sentLine.headings, sentFrame: sentLine.frame, sentOpacity: sentLine.alphaValue, hovered: sentLine.line.hovered || sentLine.earlier.hovered)
        if let drawn, drawn.of == now { return drawn.image }
        guard let rep = bitmapImageRepForCachingDisplay(in: bounds) else { return nil }
        cacheDisplay(in: bounds, to: rep)
        let image = NSImage(size: bounds.size)
        image.addRepresentation(rep)
        drawn = (now, image)
        return image
    }

    /// The block's frame for `[state]`, in the window's coordinates, or nil while it is not shown.
    var shownFrame: NSRect? { visible && content?.isAgents == true ? frame : nil }

    // MARK: Measuring

    /// How much room the block takes above the frame when it wraps at `wrap`: its own height and the
    /// gap under it. What the editor's room keeps for it (`StackLayout.annotationFrame`,
    /// `AnnotationController.prepare`).
    static func spaceAbove(_ content: Content, wrap: CGFloat, ui: UITweaks) -> CGFloat {
        let parts = parts(of: content, wrap: wrap, ui: ui)
        let ownRow = content.sent && !sentFitsBeside(content, parts, wrap: wrap, ui: ui)
        return size(of: parts, ownRow: ownRow, ui: ui).height + ui.agentTitleGap
    }

    /// Whether the sender's row leaves the sent line `ui.sentLineMinWidth`. It takes no height there, and
    /// never meets a long title or description.
    private static func sentFitsBeside(_ content: Content, _ parts: Parts, wrap: CGFloat, ui: UITweaks) -> Bool {
        guard content.sent, parts.sender != .zero else { return false }
        return wrap - ui.annotationCornerRadius - senderWidth(parts, ui) - ui.sentLineGap >= ui.sentLineMinWidth
    }

    private static func senderWidth(_ parts: Parts, _ ui: UITweaks) -> CGFloat {
        ui.agentSenderLogoSize + ui.agentSenderLogoGap + parts.sender.width
    }

    /// The least room between the block and the top of the zoom's room: twice the gap under it.
    static func marginAbove(_ ui: UITweaks) -> CGFloat { 2 * ui.agentTitleGap }

    private typealias Parts = (sender: NSSize, title: NSSize, description: NSSize)

    private static func size(of parts: Parts, ownRow: Bool, ui: UITweaks) -> NSSize {
        let senderLine = parts.sender == .zero ? NSSize.zero
            : NSSize(width: senderWidth(parts, ui), height: max(parts.sender.height, ui.agentSenderLogoSize))
        let titled = parts.title != .zero || parts.description != .zero
        let both = parts.title != .zero && parts.description != .zero
        let sentRow = ownRow ? SentLineView.height(ui) + (senderLine != .zero || titled ? ui.sentLineRowGap : 0) : 0
        let height = senderLine.height + (senderLine != .zero && titled ? ui.agentSenderGap : 0)
            + parts.title.height + parts.description.height + (both ? ui.agentTitleLineGap : 0) + sentRow
        return NSSize(width: ceil(max(senderLine.width, parts.title.width, parts.description.width)), height: ceil(height))
    }

    /// Each part's size as its label draws it, the title and description wrapping at `wrap` and the
    /// sender's words cut short beside the logo. `.zero` for a part the content lacks.
    private static func parts(of content: Content, wrap: CGFloat, ui: UITweaks) -> Parts {
        let wrap = max(1, wrap)
        func measure(_ string: String?, _ font: NSFont, width: CGFloat) -> NSSize {
            guard let string, let cell = measuring.cell else { return .zero }
            measuring.attributedStringValue = text(string, font, .labelColor)
            let size = cell.cellSize(forBounds: NSRect(x: 0, y: 0, width: width, height: .greatestFiniteMagnitude))
            return NSSize(width: min(width, ceil(size.width)), height: ceil(size.height))
        }
        var sender = NSSize.zero
        if let words = content.sender?.words, let cell = measuringLine.cell {
            measuringLine.attributedStringValue = text(words, senderFont(ui), .labelColor)
            let size = cell.cellSize
            sender = NSSize(width: min(max(1, wrap - ui.agentSenderLogoSize - ui.agentSenderLogoGap), ceil(size.width)),
                            height: ceil(size.height))
        }
        return (sender, measure(content.title?.title, titleFont(ui), width: wrap),
                measure(content.title?.description, descriptionFont(ui), width: wrap))
    }

    private static let measuring = label()
    private static let measuringLine = label(wrapping: false)

    private static func label(wrapping: Bool = true) -> NSTextField {
        let field = wrapping ? NSTextField(wrappingLabelWithString: "") : NSTextField(labelWithString: "")
        field.isSelectable = false
        field.lineBreakMode = wrapping ? .byWordWrapping : .byTruncatingTail
        field.cell?.truncatesLastVisibleLine = !wrapping
        return field
    }

    private static func senderFont(_ ui: UITweaks) -> NSFont {
        let semibold = NSFont.preferredFont(forTextStyle: .subheadline).fontDescriptor
            .addingAttributes([.traits: [NSFontDescriptor.TraitKey.weight: NSFont.Weight.semibold]])
        return NSFont(descriptor: semibold, size: ui.agentSenderSize) ?? .systemFont(ofSize: ui.agentSenderSize, weight: .semibold)
    }

    private static func titleFont(_ ui: UITweaks) -> NSFont { .systemFont(ofSize: ui.agentTitleSize, weight: .semibold) }
    private static func descriptionFont(_ ui: UITweaks) -> NSFont { .systemFont(ofSize: ui.agentDescriptionSize) }

    private static func text(_ string: String?, _ font: NSFont, _ colour: NSColor) -> NSAttributedString {
        NSAttributedString(string: string ?? "", attributes: [.font: font, .foregroundColor: colour])
    }
}
