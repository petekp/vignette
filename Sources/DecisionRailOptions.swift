import SwiftUI

/// What an option's card shows.
struct DecisionOptionLook: Equatable {
    let isLit: Bool
    let isAnswer: Bool
    let isAnswered: Bool
    let isLocked: Bool
    let isFolded: Bool
    /// How long ago the answer was given, "13 min ago", on the first of its cards.
    let age: String?
    /// The person's words with the answer, on the last of its cards.
    let said: String?
    var isPointedAt = false

    init(_ option: Decision.Option, in rail: DecisionRail, now: Date, isPointedAt: Bool) {
        isLit = rail.isLit(option)
        isAnswer = rail.isAnswer(option)
        isAnswered = rail.answer != nil
        isLocked = rail.isLocked(option)
        isFolded = rail.isFolded
        let answers = rail.question.options.filter(rail.isAnswer)
        age = option.id == answers.first?.id ? rail.answer?.age(now: now) : nil
        said = option.id == answers.last?.id ? rail.answer?.words : nil
        self.isPointedAt = isPointedAt && !isLocked && !isFolded
    }

    var takesPresses: Bool { !isLocked && !isFolded }
    var stepsBack: Bool { isAnswered && !isLit && !isAnswer && !isPointedAt }

    @MainActor
    func face(of option: Decision.Option, dark: Bool) -> RailFace.Look {
        let tint = option.isDestructive ? Color(nsColor: .systemRed) : Color.accentColor
        let fill = if isLit { tint.opacity(0.2) } else if isLocked { Color.clear } else if isPointedAt {
            dark ? Color.white.opacity(0.09) : Color(white: 0.945)
        } else { dark ? Color.white.opacity(0.055) : .white }
        let edge = isLit ? tint : isAnswer ? tint.opacity(0.55) : Color.primary.opacity(dark ? 0.09 : 0.1)
        return RailFace.Look(fill: fill, edge: edge, lineWidth: isLit ? 1.5 : isAnswer ? 1 : 0.5, opacity: stepsBack ? 0.55 : 1)
    }
}

/// An option's card. It takes its presses itself, on the whole of its place, and VoiceOver reads and presses the button in it.
final class DecisionOptionCard: RailBox {
    let option: Decision.Option
    let face = RailFace(cornerRadius: 10)
    /// Holds the words, which fade as an edge passes over them.
    let words = RailBox()
    /// The description's part of an answer's words, which fades by itself.
    let detail = CALayer()
    private(set) var size = DecisionRailPlaces.RowSize()
    private let label: DecisionRail.Label
    /// What the words show, which can be behind `look` while the card folds away.
    private let state: RailPartState<DecisionOptionLook>
    private var look: DecisionOptionLook
    private let onPress: () -> Void
    private let onSize: () -> Void
    private var cardHeight: CGFloat = 0
    private var detailHeight: CGFloat = 0
    private let mask = CALayer()
    private let aboveDetail = CALayer()

    init(_ option: Decision.Option, label: DecisionRail.Label, look: DecisionOptionLook, onPress: @escaping () -> Void, onSize: @escaping () -> Void) {
        self.option = option
        self.label = label
        self.onPress = onPress
        self.onSize = onSize
        self.look = look
        state = RailPartState(look)
        super.init(clips: true)
        addSubview(face)
        addSubview(words)
        for part in [aboveDetail, detail] {
            part.anchorPoint = .zero
            part.backgroundColor = .black
            mask.addSublayer(part)
        }
        mask.anchorPoint = .zero
        size.isAnswer = look.isAnswer
    }

    var isMeasured: Bool { cardHeight > 0 }
    var hasWords: Bool { !words.subviews.isEmpty }

    /// Lays out and draws the card's words, which a card that opens folded away gets once the rail is on screen.
    func addWords() {
        guard !hasWords else { return }
        words.addSubview(RailPartHost(
            DecisionOptionWords(option: option, label: label, state: state, onPress: onPress, onDetail: { [weak self] in self?.detailHeight = $0; self?.measured() }),
            onHeight: { [weak self] in self?.cardHeight = $0; self?.measured() }))
    }

    private func measured() {
        guard isMeasured else { return }
        let full = cardHeight + DecisionRailView.optionGap
        let next = DecisionRailPlaces.RowSize(isAnswer: look.isAnswer, full: full, folded: full - detailHeight)
        guard next != size else { return }
        size = next
        fitMask()
        onSize()
    }

    private func fitMask() {
        let width = DecisionRailView.cardWidth, split = cardHeight - DecisionRailPlaces.cardFoot - detailHeight
        let fades = size.isAnswer && detailHeight > 0
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        mask.frame = CGRect(x: 0, y: 0, width: width, height: cardHeight)
        aboveDetail.frame = CGRect(x: 0, y: 0, width: width, height: split)
        detail.frame = CGRect(x: 0, y: split, width: width, height: cardHeight - split)
        words.layer?.mask = fades ? mask : nil
        CATransaction.commit()
    }

    /// With `wordsWait` the words stay as they are until the next call without it.
    func show(_ look: DecisionOptionLook, wordsWait: Bool = false) {
        let before = self.look
        self.look = look
        if !wordsWait { state.show(look) }
        if look.isAnswer != size.isAnswer { measured() }
        let settings = Settings.shared, isDark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        let duration = before.isLit != look.isLit ? 0.2 * settings.motionScale : before.stepsBack != look.stepsBack ? 0.2 * settings.fadeScale : 0
        face.show(look.face(of: option, dark: isDark), duration: duration)
        if !look.takesPresses { isPressed = false }
        setAccessibilityHidden(look.isFolded && !look.isAnswer)
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        show(look)
    }

    /// How much of the card shows as the list folds.
    var shown: CGFloat = 1 { didSet { fade() } }

    private func fade() { layer?.opacity = Float(shown * (isPressed ? 0.8 : 1)) }

    // MARK: The press

    private var isPressed = false { didSet { fade() } }

    override func hitTest(_ point: NSPoint) -> NSView? {
        look.takesPresses && frame.contains(point) ? self : nil
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { isPressed = true }
    override func mouseDragged(with event: NSEvent) { isPressed = holds(event) }

    override func mouseUp(with event: NSEvent) {
        isPressed = false
        if holds(event), look.takesPresses { onPress() }
    }

    private func holds(_ event: NSEvent) -> Bool { bounds.contains(convert(event.locationInWindow, from: nil)) }
}

/// The words of an option's card, with its label, its key and the answer's check.
private struct DecisionOptionWords: View {
    let option: Decision.Option
    let label: DecisionRail.Label
    @ObservedObject var state: RailPartState<DecisionOptionLook>
    let onPress: () -> Void
    let onDetail: (CGFloat) -> Void
    @Environment(\.colorScheme) private var colorScheme

    private var dark: Bool { colorScheme == .dark }
    private var quiet: Color { DecisionRailView.quiet(dark: dark) }

    /// Two no-break spaces, so the quiet words wrap with the title's last word and never sit alone on a line.
    private static let quietJoin = "\u{00A0}\u{00A0}"
    /// The most lines of the answer's words the card shows.
    private static let answerLines = 6

    /// How faint a title is while its option steps back. A red one has less contrast to give.
    private static func steppedBack(isRed: Bool) -> Double { isRed ? 0.85 : 0.7 }

    var body: some View {
        let look = state.value
        let words = DecisionRailView.accentWords(dark: dark), red = DecisionRailView.destructiveWords(dark: dark)
        let letter = look.isLocked ? quiet : option.isDestructive ? red : look.isLit && !look.isAnswered ? words : quiet
        let title = look.isLocked && !look.isAnswer ? quiet : option.isDestructive ? red : .primary
        let sentEarlier = look.isLocked && !look.isAnswer ? Self.quietJoin + "sent earlier" : ""
        Button(action: onPress) {
            HStack(alignment: .top, spacing: 10) {
                HStack(alignment: .optionTitle, spacing: 10) {
                    Text(label.label).font(.system(size: 13.5, weight: .semibold)).foregroundStyle(letter)
                        .fixedSize().frame(minWidth: 14).frame(height: look.isAnswer ? 0 : nil)
                        .opacity(look.isAnswer ? 0 : 1)
                        .overlay { if look.isAnswer { Check(color: option.isDestructive ? red : words) } }
                        .alignmentGuide(.optionTitle) { $0[.firstTextBaseline] }
                    VStack(alignment: .leading, spacing: 0) {
                        if let age = look.age {
                            Text("Your answer · \(age)").font(.system(size: 12, weight: .semibold)).foregroundStyle(words)
                                .padding(.bottom, 2)
                        } else if option.recommended, !look.isAnswered {
                            Text("Recommended").font(.system(size: 11.5, weight: .semibold)).foregroundStyle(words)
                                .padding(.top, 1).padding(.bottom, 2)
                        }
                        (Text(label.title).font(.system(size: 13.5, weight: .medium)).foregroundColor(title)
                         + Text(sentEarlier).font(.system(size: 11.5)).foregroundColor(quiet))
                            .fixedSize(horizontal: false, vertical: true)
                            .opacity(look.stepsBack && !look.isLocked ? Self.steppedBack(isRed: option.isDestructive) : 1)
                            .alignmentGuide(.optionTitle) { $0[.firstTextBaseline] }
                        if let said = look.said {
                            Text("“\(said)”").font(.system(size: 13)).foregroundStyle(.primary.opacity(0.85))
                                .lineLimit(Self.answerLines).fixedSize(horizontal: false, vertical: true)
                                .padding(.top, 6)
                        }
                        if let detail = option.detail {
                            Text(detail).font(.system(size: 12)).foregroundStyle(quiet).lineSpacing(1.8)
                                .fixedSize(horizontal: false, vertical: true)
                                .padding(.top, 4)
                                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { onDetail($0) }
                                .accessibilityHidden(look.isFolded)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .alignmentGuide(.optionTitle) { $0[look.isAnswer ? .firstTextBaseline : .optionTitle] }
                }
                if let key = label.key, !look.isLocked, !look.isAnswer {
                    Text("\(key)").font(.system(size: 11, design: .monospaced)).foregroundStyle(Color.primary.opacity(dark ? 0.35 : 0.4)).padding(.top, 2)
                }
            }
            .padding(.top, DecisionRailPlaces.cardTop).padding(.bottom, DecisionRailPlaces.cardFoot).padding(.horizontal, 11.5)
            .contentShape(.accessibility, Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityRemoveTraits(look.takesPresses ? [] : .isButton)
        .animation(Anim.spring(0.2 * Settings.shared.motionScale), value: look.isLit)
        .animation(Anim.spring(0.2 * Settings.shared.fadeScale), value: look.stepsBack)
    }
}

/// The check in place of the answer's label.
private struct Check: View {
    let color: Color

    var body: some View {
        Path { path in
            path.move(to: CGPoint(x: 3, y: 8))
            path.addLine(to: CGPoint(x: 6.2, y: 11.2))
            path.addLine(to: CGPoint(x: 12, y: 4.6))
        }
        .stroke(color, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
        .frame(width: 15, height: 15)
        .accessibilityLabel("Picked")
    }
}

private extension VerticalAlignment {
    private enum OptionTitle: AlignmentID {
        static func defaultValue(in context: ViewDimensions) -> CGFloat { context[.firstTextBaseline] }
    }
    /// The baseline of an option's title, which its letter shares when "Recommended" is over the title.
    static let optionTitle = VerticalAlignment(OptionTitle.self)
}
