import AppKit

/// All of what was sent, over the top of the picture while the pointer rests on a line too short to say
/// it (`SentLineView.isCut`). It takes no press.
@MainActor
final class SentWordsCard: NSView {
    private let heading = NSTextField(wrappingLabelWithString: ""), words = NSTextField(wrappingLabelWithString: "")
    private var pending: DispatchWorkItem?

    private static let maxWidth: CGFloat = 430, maxLines = 14, padding = CGSize(width: 12, height: 10), gap: CGFloat = 3
    /// How long the pointer rests on the line first. A dwell, not motion, so the motion scale leaves it.
    private static let wait: TimeInterval = 0.45

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        alphaValue = 0
        isHidden = true
        layer?.cornerRadius = 10
        layer?.cornerCurve = .continuous
        layer?.borderWidth = 0.5
        layer?.shadowOpacity = 0.3
        layer?.shadowRadius = 12
        layer?.shadowOffset = CGSize(width: 0, height: -4)
        for field in [heading, words] { field.isSelectable = false; addSubview(field) }
        words.maximumNumberOfLines = Self.maxLines
        words.cell?.truncatesLastVisibleLine = true
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func accessibilityChildren() -> [Any]? { [] }

    override func updateLayer() {
        layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
        layer?.borderColor = NSColor.separatorColor.cgColor
    }

    override var wantsUpdateLayer: Bool { true }

    /// Shows `sent` with its top left corner at `corner`, moved left to stay under `right`, once the
    /// pointer has rested.
    func open(_ sent: SentMessage, at corner: NSPoint, right: CGFloat, ui: UITweaks) {
        pending?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            heading.attributedStringValue = NSAttributedString(string: sent.heading(now: Date()), attributes: [
                .font: SentLineView.headingFont(ui), .foregroundColor: NSColor.secondaryLabelColor,
            ])
            words.attributedStringValue = NSAttributedString(string: sent.typed ?? sent.words ?? "", attributes: [
                .font: NSFont.systemFont(ofSize: ui.agentDescriptionSize), .foregroundColor: NSColor.labelColor,
            ])
            place(at: corner, right: right)
            isHidden = false
            fade.animate(to: 1, duration: ui.agentTitleFade * Settings.shared.fadeScale)
        }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.wait, execute: work)
    }

    func close(at once: Bool = false) {
        pending?.cancel()
        pending = nil
        guard !isHidden else { return }
        let seconds = once ? 0 : Settings.shared.data.ui.agentTitleFade * Settings.shared.fadeScale
        fade.animate(to: 0, duration: seconds) { [weak self] in self?.isHidden = true }
    }

    private lazy var fade = Tween(initial: 0) { [weak self] alpha in self?.alphaValue = alpha }

    private func place(at corner: NSPoint, right: CGFloat) {
        let widest = Self.maxWidth - 2 * Self.padding.width
        func size(_ field: NSTextField) -> NSSize {
            field.preferredMaxLayoutWidth = widest
            let size = field.sizeThatFits(NSSize(width: widest, height: .greatestFiniteMagnitude))
            return NSSize(width: min(widest, ceil(size.width)), height: ceil(size.height))
        }
        let head = size(heading), body = size(words)
        let width = max(head.width, body.width) + 2 * Self.padding.width
        let height = head.height + Self.gap + body.height + 2 * Self.padding.height
        frame = NSRect(x: min(corner.x, right - width), y: corner.y - height, width: width, height: height)
        words.frame = NSRect(x: Self.padding.width, y: Self.padding.height, width: body.width, height: body.height)
        heading.frame = NSRect(x: Self.padding.width, y: words.frame.maxY + Self.gap, width: head.width, height: head.height)
    }
}
