import SwiftUI

/// The options' cards. Equal while the question's state is, so a longer message or an opened note does not
/// lay them out again.
struct DecisionOptions: View, Equatable {
    let rail: DecisionRail
    let pulses: Int
    let onStage: (String) -> Void
    let onPoint: (String?) -> Void
    @State private var pointed: String?
    @Environment(\.colorScheme) private var colorScheme

    private var motion: Double { Settings.shared.motionScale }
    private var dark: Bool { colorScheme == .dark }
    private var quiet: Color { DecisionRailView.quiet(dark: dark) }

    nonisolated static func == (a: Self, b: Self) -> Bool { a.rail == b.rail && a.pulses == b.pulses }

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(zip(rail.question.options, rail.labels)), id: \.0.id) { option, label in
                optionRow(option, label: label)
            }
        }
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
        let staged = rail.staged.contains(option.id)
        let locked = rail.isLocked(option)
        let pointedAt = pointed == option.id && !locked
        let tint = option.isDestructive ? Color(nsColor: .systemRed) : Color.accentColor
        let words = Self.accentWords(dark: dark)
        let letter = locked ? quiet : option.isDestructive ? tint : staged ? words : quiet
        let title = locked ? quiet : option.isDestructive ? tint : .primary
        let sentEarlier = rail.sentAt(option) == nil ? "" : Self.quietJoin + "sent earlier"
        let button = Button { onStage(option.id) } label: {
            HStack(alignment: .top, spacing: 10) {
                HStack(alignment: .optionTitle, spacing: 10) {
                    Text(label.label).font(.system(size: 13.5, weight: .semibold)).foregroundStyle(letter)
                        .fixedSize().frame(minWidth: 14)
                        .alignmentGuide(.optionTitle) { $0[.firstTextBaseline] }
                    VStack(alignment: .leading, spacing: 0) {
                        if option.recommended {
                            Text("Recommended").font(.system(size: 11.5, weight: .semibold)).foregroundStyle(words)
                                .padding(.top, 1).padding(.bottom, 2)
                        }
                        (Text(label.title).font(.system(size: 13.5, weight: .medium)).foregroundColor(title)
                         + Text(sentEarlier).font(.system(size: 11.5)).foregroundColor(quiet))
                            .fixedSize(horizontal: false, vertical: true)
                            .alignmentGuide(.optionTitle) { $0[.firstTextBaseline] }
                        if let detail = option.detail {
                            Text(detail).font(.system(size: 12)).foregroundStyle(quiet).lineSpacing(1.8)
                                .fixedSize(horizontal: false, vertical: true)
                                .padding(.top, 4)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                if let key = label.key, !locked {
                    Text("\(key)").font(.system(size: 11, design: .monospaced)).foregroundStyle(Color.primary.opacity(dark ? 0.35 : 0.4)).padding(.top, 2)
                }
            }
            .padding(.top, 10).padding(.bottom, 11).padding(.horizontal, 11.5)
            .background(locked ? .clear : rowFill(staged: staged, pointed: pointedAt, tint: tint), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(staged ? tint : Color.primary.opacity(dark ? 0.09 : 0.1), lineWidth: staged ? 1.5 : 0.5))
            .padding(.vertical, DecisionRailView.optionGap / 2)
            .contentShape(Rectangle())
        }
        return Group {
            if locked { button.buttonStyle(LockedOptionStyle()).disabled(true) } else { button.buttonStyle(.plain) }
        }
        .onHover { inside in
            if inside {
                pointed = option.id
                onPoint(option.id)
            } else if pointed == option.id {
                pointed = nil
                onPoint(nil)
            }
        }
        .animation(Anim.spring(0.2 * motion), value: staged)
    }

    private func rowFill(staged: Bool, pointed: Bool, tint: Color) -> Color {
        if staged { return tint.opacity(0.2) }
        if pointed { return dark ? Color.white.opacity(0.09) : Color(white: 0.945) }
        return dark ? Color.white.opacity(0.055) : .white
    }

    /// The accent colour for words, lighter in dark and darker in light so small ones read well.
    private static func accentWords(dark: Bool) -> Color {
        let accent = NSColor.controlAccentColor.usingColorSpace(.sRGB) ?? .controlAccentColor
        return Color(nsColor: accent.blended(withFraction: dark ? 0.4 : 0.2, of: dark ? .white : .black) ?? accent)
    }
}

/// Keeps a locked option's words as strong as the other options' details. The plain style dims a disabled button.
private struct LockedOptionStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { configuration.label }
}

private extension VerticalAlignment {
    private enum OptionTitle: AlignmentID {
        static func defaultValue(in context: ViewDimensions) -> CGFloat { context[.firstTextBaseline] }
    }
    /// The baseline of an option's title, which its letter shares when "Recommended" is over the title.
    static let optionTitle = VerticalAlignment(OptionTitle.self)
}
