import SwiftUI

/// The options' cards. Equal while the question's state is, so a longer message or an opened note does not
/// lay them out again. Folded to the answer, the other cards keep their places above and below it, outside
/// the area shown, so the whole list moves as one piece.
struct DecisionOptions: View, Equatable {
    let rail: DecisionRail
    let pulses: Int
    /// How long ago the answer was given, "13 min ago". Nil while the question has none.
    let age: String?
    let onStage: (String) -> Void
    let onPoint: (String?) -> Void
    @State private var pointed: String?
    @Environment(\.colorScheme) private var colorScheme

    private var motion: Double { Settings.shared.motionScale }
    private var dark: Bool { colorScheme == .dark }
    private var quiet: Color { DecisionRailView.quiet(dark: dark) }

    nonisolated static func == (a: Self, b: Self) -> Bool { a.rail == b.rail && a.pulses == b.pulses && a.age == b.age }

    var body: some View {
        FoldingRows(isFolded: rail.isFolded) {
            ForEach(Array(zip(rail.question.options, rail.labels)), id: \.0.id) { option, label in
                let folded = rail.isFolded && !rail.isAnswer(option)
                Uncovered(isWhole: rail.isAnswer(option)) { optionRow(option, label: label) }
                    .coordinateSpace(.named(OpenArea.row))
                    .clipped()
                    .opacity(folded ? 0 : 1)
                    .allowsHitTesting(!folded)
                    .accessibilityHidden(folded)
                    .layoutValue(key: FoldingRows.IsAnswer.self, value: rail.isAnswer(option))
            }
        }
        .clipShape(Sides())
        .padding(.vertical, -DecisionRailView.optionGap / 2)
        .keyframeAnimator(initialValue: CGFloat(1), trigger: pulses) { content, scale in
            content.scaleEffect(scale, anchor: .leading)
        } keyframes: { _ in
            SpringKeyframe(motion > 0 ? 1.025 : 1, duration: 0.12 * max(motion, 0.01))
            SpringKeyframe(1, duration: 0.3 * max(motion, 0.01), spring: .bouncy)
        }
    }

    /// Two no-break spaces, so the quiet words wrap with the title's last word and never sit alone on a line.
    private static let quietJoin = "\u{00A0}\u{00A0}"

    private func optionRow(_ option: Decision.Option, label: DecisionRail.Label) -> some View {
        let lit = rail.isLit(option), isAnswer = rail.isAnswer(option)
        let locked = rail.isLocked(option), still = locked || rail.isFolded
        let pointedAt = pointed == option.id && !still
        let stepsBack = rail.answer != nil && !lit && !isAnswer && !pointedAt
        let tint = option.isDestructive ? Color(nsColor: .systemRed) : Color.accentColor
        let words = Self.accentWords(dark: dark)
        let letter = locked ? quiet : option.isDestructive ? tint : lit && rail.answer == nil ? words : quiet
        let title = locked && !isAnswer ? quiet : option.isDestructive ? tint : .primary
        let sentEarlier = locked && !isAnswer ? Self.quietJoin + "sent earlier" : ""
        let answers = rail.question.options.filter(rail.isAnswer)
        let edge = lit ? tint : isAnswer ? tint.opacity(0.55) : Color.primary.opacity(dark ? 0.09 : 0.1)
        let button = Button { onStage(option.id) } label: {
            HStack(alignment: .top, spacing: 10) {
                HStack(alignment: .optionTitle, spacing: 10) {
                    Text(label.label).font(.system(size: 13.5, weight: .semibold)).foregroundStyle(letter)
                        .fixedSize().frame(minWidth: 14).frame(height: isAnswer ? 0 : nil)
                        .opacity(isAnswer ? 0 : 1)
                        .overlay { if isAnswer { Check(color: option.isDestructive ? tint : words) } }
                        .alignmentGuide(.optionTitle) { $0[.firstTextBaseline] }
                    VStack(alignment: .leading, spacing: 0) {
                        if let age, option.id == answers.first?.id {
                            Text("Your answer · \(age)").font(.system(size: 12, weight: .semibold)).foregroundStyle(words)
                                .padding(.bottom, 2)
                        } else if option.recommended, rail.answer == nil {
                            Text("Recommended").font(.system(size: 11.5, weight: .semibold)).foregroundStyle(words)
                                .padding(.top, 1).padding(.bottom, 2)
                        }
                        (Text(label.title).font(.system(size: 13.5, weight: .medium)).foregroundColor(title)
                         + Text(sentEarlier).font(.system(size: 11.5)).foregroundColor(quiet))
                            .fixedSize(horizontal: false, vertical: true)
                            .opacity(stepsBack && !locked ? 0.7 : 1)
                            .alignmentGuide(.optionTitle) { $0[.firstTextBaseline] }
                        if let said = rail.answer?.words, option.id == answers.last?.id {
                            Text("“\(said)”").font(.system(size: 13)).foregroundStyle(.primary.opacity(0.85))
                                .lineLimit(Self.answerLines).fixedSize(horizontal: false, vertical: true)
                                .padding(.top, 6)
                        }
                        if let detail = option.detail {
                            Uncovered {
                                Text(detail).font(.system(size: 12)).foregroundStyle(quiet).lineSpacing(1.8)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .padding(.top, 4)
                                    .modifier(FadesInUncovered(by: [OpenArea.card]))
                            }
                            .accessibilityHidden(rail.isFolded)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .alignmentGuide(.optionTitle) { $0[isAnswer ? .firstTextBaseline : .optionTitle] }
                }
                if let key = label.key, !locked, !isAnswer {
                    Text("\(key)").font(.system(size: 11, design: .monospaced)).foregroundStyle(Color.primary.opacity(dark ? 0.35 : 0.4)).padding(.top, 2)
                }
            }
            .modifier(FadesInUncovered(by: [OpenArea.list, OpenArea.row]))
            .padding(.top, 10).padding(.bottom, 11).padding(.horizontal, 11.5)
            .coordinateSpace(.named(OpenArea.card))
            .background((locked && !lit ? .clear : rowFill(lit: lit, pointed: pointedAt, tint: tint)).opacity(stepsBack ? 0.55 : 1), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(edge.opacity(stepsBack ? 0.55 : 1), lineWidth: lit ? 1.5 : isAnswer ? 1 : 0.5))
            .padding(.vertical, DecisionRailView.optionGap / 2)
            .contentShape(Rectangle())
        }
        return Group {
            button.buttonStyle(OptionStyle(presses: !still)).allowsHitTesting(!still)
                .accessibilityRemoveTraits(still ? .isButton : [])
        }
        .contentShape(Rectangle())
        .onHover { inside in
            if inside {
                pointed = option.id
                onPoint(option.id)
            } else if pointed == option.id {
                pointed = nil
                onPoint(nil)
            }
        }
        .animation(Anim.spring(0.2 * motion), value: lit)
        .animation(Anim.spring(0.2 * Settings.shared.fadeScale), value: stepsBack)
    }

    /// The most lines of the answer's words the card shows.
    private static let answerLines = 6

    private func rowFill(lit: Bool, pointed: Bool, tint: Color) -> Color {
        if lit { return tint.opacity(0.2) }
        if pointed { return dark ? Color.white.opacity(0.09) : Color(white: 0.945) }
        return dark ? Color.white.opacity(0.055) : .white
    }

    /// The accent colour for words, lighter in dark and darker in light so small ones read well.
    static func accentWords(dark: Bool) -> Color {
        let accent = NSColor.controlAccentColor.usingColorSpace(.sRGB) ?? .controlAccentColor
        return Color(nsColor: accent.blended(withFraction: dark ? 0.4 : 0.2, of: dark ? .white : .black) ?? accent)
    }
}

/// One style for a card that takes a press and one that doesn't, so a card stays the same view as it becomes
/// the answer.
private struct OptionStyle: ButtonStyle {
    let presses: Bool
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(presses && configuration.isPressed ? 0.8 : 1)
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

/// Everything between the cards' top and foot, with room at the sides.
private struct Sides: Shape {
    func path(in rect: CGRect) -> Path { Path(rect.insetBy(dx: -12, dy: 0)) }
}

/// Rows one under the other. Folded, only the answers' rows show, as short as they go, and the others are
/// above and below the area this takes. The size is the one it is going to, so the rail's own spring starts
/// with this one, and the places are laid out again at each step of the way.
private struct FoldingRows: Layout {
    struct IsAnswer: LayoutValueKey { static let defaultValue = false }

    let isFolded: Bool
    private var fold: CGFloat

    init(isFolded: Bool) {
        self.isFolded = isFolded
        fold = isFolded ? 1 : 0
    }

    var animatableData: CGFloat {
        get { fold }
        set { fold = newValue }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = subviews.map { Row($0, width: proposal.width) }
        return CGSize(width: proposal.width ?? 0, height: rows.reduce(0) { $0 + $1.height(fold: isFolded ? 1 : 0) })
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let rows = subviews.map { Row($0, width: bounds.width) }
        let first = rows.firstIndex(where: \.isAnswer) ?? 0, last = rows.lastIndex(where: \.isAnswer) ?? rows.count
        var y = bounds.minY - fold * rows[..<first].reduce(0) { $0 + $1.full }
        for (index, row) in rows.enumerated() {
            let isBetweenAnswers = first < index && index < last
            let height = row.isAnswer || isBetweenAnswers ? row.height(fold: fold) : row.full
            subviews[index].place(at: CGPoint(x: bounds.minX, y: y), proposal: ProposedViewSize(width: bounds.width, height: height))
            y += height
        }
    }

    private struct Row {
        let isAnswer: Bool
        let full: CGFloat
        let folded: CGFloat

        init(_ row: LayoutSubview, width: CGFloat?) {
            isAnswer = row[IsAnswer.self]
            full = row.sizeThatFits(ProposedViewSize(width: width, height: nil)).height
            folded = isAnswer ? row.sizeThatFits(ProposedViewSize(width: width, height: 0)).height : 0
        }

        func height(fold: CGFloat) -> CGFloat { full + (folded - full) * fold }
    }
}

/// What uncovers an option's words, by the name of its coordinate space.
enum OpenArea {
    /// The part of the list that shows, which `DecisionRailView` opens and closes.
    static let list = "decision-list"
    fileprivate static let row = "decision-row"
    fileprivate static let card = "decision-card"
}

/// Keeps words clear while an edge that opens over them is on them, and fades them in as it moves on, so no line shows cut
/// through. At rest every edge is at least `room` past the words.
private struct FadesInUncovered: ViewModifier {
    let by: [String]
    private nonisolated static let room: CGFloat = 10
    /// The list's top edge is this far over the first card.
    private nonisolated static let overFirstCard: CGFloat = 10

    init(by areas: [String]) { by = areas }

    func body(content: Content) -> some View {
        content.visualEffect { [by] words, place in
            let past = by.map { area in
                guard let shown = place.bounds(of: .named(area)) else { return Self.room }
                let below = shown.maxY - place.size.height
                return area == OpenArea.list ? min(below, -shown.minY - Self.overFirstCard) : below
            }
            return words.opacity(min(1, max(0, (past.min() ?? Self.room) / Self.room)))
        }
    }
}

/// Takes from nothing to its content's whole height, as offered, with the content's top at its own. `isWhole` leaves the
/// height to the content.
private struct Uncovered: Layout {
    var isWhole = false

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let whole = subviews.first?.sizeThatFits(ProposedViewSize(width: proposal.width, height: isWhole ? proposal.height : nil)) ?? .zero
        guard !isWhole else { return whole }
        return CGSize(width: whole.width, height: max(0, min(whole.height, proposal.height ?? whole.height)))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(width: bounds.width, height: isWhole ? bounds.height : nil))
    }
}

private extension VerticalAlignment {
    private enum OptionTitle: AlignmentID {
        static func defaultValue(in context: ViewDimensions) -> CGFloat { context[.firstTextBaseline] }
    }
    /// The baseline of an option's title, which its letter shares when "Recommended" is over the title.
    static let optionTitle = VerticalAlignment(OptionTitle.self)
}
