import AppKit

extension CommentWords {
    /// A posted comment's words, and the tags in them that glow.
    struct Posted: Equatable {
        var text = NSAttributedString()
        var tags: [NSRange] = []
    }

    /// `words` in `color`. The tags that sent them to `session` are clear in the text, since
    /// `CommentWordsView` draws those itself. When `muted` they are in `color` too, and none glows.
    static func posted(_ words: String, color: NSColor, muted: Bool, session: TagSession?) -> Posted {
        let text = NSMutableAttributedString(string: words)
        style(text, color: color, tagColor: muted ? color : .clear, session: session)
        let glow = session != nil && !muted
        return Posted(text: text, tags: glow ? CommentTarget.tags(in: words, session: session).map(\.range) : [])
    }
}

/// A comment's words in the popover. A tag that sent the comment glows, and while the agent works on the
/// comment, light moves through its letters (`TagLight`).
///
/// The tag's letters are layers beside the label, because AppKit blends a label that uses a system label
/// colour with what is behind the popover, and that would dull them. The glow goes behind the label.
final class CommentWordsView: NSView {
    private let label = NSTextField(wrappingLabelWithString: "")
    private let glow = CanvasView()
    private let letters = CanvasView()
    private var words = CommentWords.Posted()
    private var light = TagLight(steady: Settings.shared.motionScale == 0)
    private var tags: [TagLayers] = []
    private var tagsPlaced: Placed?
    private var colors: TagColors?
    private var link: ScreenLink?
    private var lastTick: CFTimeInterval?
    private var observers: [Any] = []

    /// What the tags' layers were made for.
    private struct Placed: Equatable {
        let words: CommentWords.Posted
        let frame: CGRect
        let scale: CGFloat
    }

    var wrapsAt: CGFloat { label.preferredMaxLayoutWidth }

    override var isFlipped: Bool { true }

    init(font: NSFont?, wrapsAt width: CGFloat) {
        super.init(frame: .zero)
        label.font = font
        label.isSelectable = false
        label.preferredMaxLayoutWidth = width
        label.translatesAutoresizingMaskIntoConstraints = false
        for view in [glow, label, letters] as [NSView] { addSubview(view) }
        for constraint in [label.leadingAnchor.constraint(equalTo: leadingAnchor), label.trailingAnchor.constraint(equalTo: trailingAnchor),
                           label.topAnchor.constraint(equalTo: topAnchor), label.bottomAnchor.constraint(equalTo: bottomAnchor)] {
            constraint.isActive = true
        }
        let center = NotificationCenter.default
        observers = [
            center.addObserver(forName: NSWindow.didChangeOcclusionStateNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.runWhileMoving() }
            },
            center.addObserver(forName: NSColor.systemColorsDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.recolor() }
            },
        ]
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    isolated deinit { observers.forEach(NotificationCenter.default.removeObserver) }

    /// Shows `words`, with light in their tags while `isWorkedOn`. A copy of the words as they were fades out
    /// over them, its light still moving, and new words fade in under it.
    func show(_ words: CommentWords.Posted, isWorkedOn: Bool, over duration: Double) {
        if words != self.words {
            let before = self.words
            if duration > 0, window != nil, before.text.length > 0, let superview {
                PopoverFade.fadeOut(copyAsShown(), at: frame, in: superview, above: self, over: duration)
                if before.text.string != words.text.string { PopoverFade.alpha(self, from: 0, to: 1, over: duration) }
            }
            take(words)
        }
        light.turn(on: isWorkedOn && !words.tags.isEmpty)
        runWhileMoving()
    }

    private func take(_ words: CommentWords.Posted) {
        self.words = words
        label.attributedStringValue = words.text
        if words.tags.isEmpty { light = TagLight(steady: Settings.shared.motionScale == 0) }
        needsLayout = true
    }

    private func copyAsShown() -> CommentWordsView {
        let copy = CommentWordsView(font: label.font, wrapsAt: label.preferredMaxLayoutWidth)
        copy.take(words)
        copy.light = light
        return copy
    }

    // MARK: The tags

    override func layout() {
        super.layout()
        // The label's frame, since a label reaches past the edges its constraints pin.
        let now = Placed(words: words, frame: label.frame, scale: window?.backingScaleFactor ?? 2)
        guard now != tagsPlaced else { return }
        tagsPlaced = now
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for view in [glow, letters] { view.frame = label.frame }
        for tag in tags { [tag.glow, tag.letters].forEach { $0.removeFromSuperlayer() } }
        tags = []
        if !words.tags.isEmpty, let cell = label.cell?.copy() as? NSTextFieldCell {
            tags = TagLayers.make(for: words, in: cell, size: label.frame.size, scale: now.scale)
            tags.forEach { tag in
                glow.host.addSublayer(tag.glow)
                letters.host.addSublayer(tag.letters)
            }
        }
        paint()
        CATransaction.commit()
        runWhileMoving()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        needsLayout = true
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        recolor()
    }

    private func recolor() {
        colors = nil
        paint()
    }

    private func paint() {
        guard !tags.isEmpty else { return }
        let colors = colors ?? makeColors(), ui = Settings.shared.data.ui
        self.colors = colors
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for tag in tags { tag.show(light, colors: colors, strength: ui.pinTagLightStrength, glow: ui.pinTagGlow) }
        CATransaction.commit()
    }

    private func makeColors() -> TagColors {
        var colors: TagColors?
        effectiveAppearance.performAsCurrentDrawingAppearance {
            let tag = CommentWords.tagColor.usingColorSpace(.sRGB), accent = NSColor.controlAccentColor.usingColorSpace(.sRGB)
            colors = TagColors(tag: tag ?? .systemBlue, accent: accent ?? .systemBlue,
                               isDark: effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua)
        }
        return colors ?? TagColors(tag: .systemBlue, accent: .systemBlue, isDark: false)
    }

    // MARK: Its light

    /// A display link runs while the light moves and the window can be seen. A window that comes back goes on
    /// from the light it had.
    private func runWhileMoving() {
        let isSeen = window.map { $0.isVisible && $0.occlusionState.contains(.visible) } ?? false
        let runs = isSeen && !tags.isEmpty && light.isMoving(motion: Settings.shared.motionScale)
        guard runs != (link != nil) else { return }
        lastTick = nil
        link?.invalidate()
        link = runs ? ScreenLink(self, #selector(tick), fullRate: true) { [weak self] in self?.window?.screen ?? NSScreen.main } : nil
    }

    @objc private func tick(_ link: CADisplayLink) {
        let time = lastTick.map { link.targetTimestamp - $0 } ?? link.duration
        lastTick = link.targetTimestamp
        step(time)
        runWhileMoving()
    }

    /// Moves the light on by `time` seconds. A comment scrolled out of sight is not painted.
    func step(_ time: Double) {
        let motion = Settings.shared.motionScale
        light.step(time, speed: Settings.shared.data.ui.pinTagLightSpeed, motion: motion)
        let isScrolledAway = visibleRect.isEmpty
        if !isScrolledAway || !light.isMoving(motion: motion) { paint() }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        runWhileMoving()
    }
}
