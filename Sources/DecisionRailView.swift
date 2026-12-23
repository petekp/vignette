import SwiftUI

/// What the decision rail draws besides the rail's own rules (`DecisionRail`): who asks, what the
/// person drew, and the moment's feedback on Return.
@MainActor
final class DecisionRailModel: ObservableObject {
    @Published var rail: DecisionRail
    /// Drives the entrance and exit.
    @Published var shown = false
    /// The session Send goes to, nil while the card names none.
    @Published var session: Session?
    /// The person's own marks and comments on the picture, which go with Send.
    @Published var marks = 0
    @Published var comments = 0
    /// Counts the presses of Return with nothing to send: each one pulses the options.
    @Published private(set) var pulses = 0
    /// Words under Send for a moment, such as Return on an option that can't be undone.
    @Published private(set) var hint: String?
    /// The rail's height with nothing scrolled: its options and words, and its foot. The panel is
    /// this tall unless the screen is shorter (`DecisionRailPanel.place`).
    @Published var naturalHeight: CGFloat = 0
    private var hintGeneration = 0

    struct Session: Equatable {
        let client: AgentClient
        let title: String
        let folder: String
    }

    init(rail: DecisionRail) { self.rail = rail }

    func pulse() { pulses += 1 }

    static let hintSeconds: TimeInterval = 2.5

    func show(hint words: String) {
        hint = words
        hintGeneration += 1
        let generation = hintGeneration
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.hintSeconds) { [weak self] in
            guard let self, hintGeneration == generation else { return }
            hint = nil
        }
    }
}

struct DecisionRailView: View {
    @ObservedObject var model: DecisionRailModel
    @ObservedObject var bar: AnnotatorToolbar.Model
    let onStage: (String) -> Void
    /// The option the pointer is on, or nil once it is on none of them.
    let onPoint: (String?) -> Void
    let onSend: () -> Void
    let onDismiss: () -> Void
    let onReturn: () -> Void
    let onMessageEnd: () -> Void
    let onClose: () -> Void
    /// Typing in the field, which takes away a key's light on the picture.
    let onType: () -> Void
    let onChooseSession: () -> Void
    @FocusState private var focused: Bool
    @State private var sayOpen = false
    @State private var pointed: String?
    @State private var heights = Heights()
    @Environment(\.colorScheme) private var colorScheme

    static let width: CGFloat = 320
    /// Room around the rail inside its panel for its shadow and its entrance.
    static let padding: CGFloat = 24
    static let sayLines = 3
    /// The space between two options' cards. Each half belongs to the card beside it, so the pointer
    /// passing from one to the next is always on one of them.
    static let optionGap: CGFloat = 6

    private var rail: DecisionRail { model.rail }
    private var card: DecisionCard { rail.card }
    private var motion: Double { Settings.shared.motionScale }
    private var dark: Bool { colorScheme == .dark }

    private struct Heights: Equatable {
        var content: CGFloat = 0
        var foot: CGFloat = 0
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    // The words above the options keep clear of the ✕ in the corner.
                    VStack(alignment: .leading, spacing: 10) {
                        if let note = card.note {
                            Text("Your note: \(note)").font(.system(size: 12)).foregroundStyle(.secondary)
                        }
                        if let say = card.say { sayText(say) }
                        Text(rail.question.prompt).font(.system(size: 14.5, weight: .semibold)).lineSpacing(1.5)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.trailing, 22)
                    options
                }
                .padding(.horizontal, 14).padding(.top, 14).padding(.bottom, 12 - Self.optionGap / 2)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(GeometryReader { g in Color.clear.preference(key: RailHeight.self, value: g.size.height) })
                .onPreferenceChange(RailHeight.self) { heights.content = $0 }
            }
            .scrollBounceBehavior(.basedOnSize)
            VStack(alignment: .leading, spacing: 8) {
                field
                if let chip = DecisionRail.chip(marks: model.marks, comments: model.comments) {
                    Text(chip).font(.system(size: 11.5)).foregroundStyle(.secondary)
                }
                if let hint = model.hint {
                    Text(hint).font(.system(size: 11.5)).foregroundStyle(Color(nsColor: .systemRed))
                        .transition(.opacity.animation(Anim.spring(0.2 * motion)))
                }
                footer
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
            .background(GeometryReader { g in Color.clear.preference(key: RailHeight.self, value: g.size.height) })
            .onPreferenceChange(RailHeight.self) { heights.foot = $0 }
        }
        .frame(width: Self.width)
        .overlay(alignment: .topTrailing) { dismissButton }
        .background { glass }
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .shadow(color: .black.opacity(0.3), radius: 14, y: 6)
        .padding(Self.padding)
        .frame(maxHeight: .infinity, alignment: .top)
        // In: slides a little from the picture and settles on a spring. Out: a short fade back.
        .opacity(model.shown ? 1 : 0)
        .offset(x: model.shown ? 0 : -10)
        .animation(entrance, value: model.shown)
        .onChange(of: bar.messageAsks) { focused = true }
        .onChange(of: heights) { model.naturalHeight = heights.content + heights.foot + 1 }
    }

    private var dismissButton: some View {
        Button(action: onDismiss) {
            Image(systemName: "xmark").font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
                .frame(width: 22, height: 22).contentShape(Circle())
        }
        .buttonStyle(DismissStyle())
        .help("Dismiss")
        .accessibilityLabel("Dismiss")
        .padding(.top, 7).padding(.trailing, 8)
    }

    private func sayText(_ say: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(say).font(.system(size: 12)).foregroundStyle(.secondary).lineSpacing(2)
                .lineLimit(sayOpen ? nil : Self.sayLines)
                .fixedSize(horizontal: false, vertical: true)
            if !sayOpen, say.count > 140 {
                Button("More") { sayOpen = true }.buttonStyle(.link).font(.system(size: 11.5))
            }
        }
    }

    private var options: some View {
        VStack(spacing: 0) {
            ForEach(Array(zip(rail.question.options, rail.labels)), id: \.0.id) { option, label in
                optionRow(option, label: label)
            }
        }
        .padding(.vertical, -Self.optionGap / 2)
        .keyframeAnimator(initialValue: CGFloat(1), trigger: model.pulses) { content, scale in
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
        let quiet = [option.recommended ? "Recommended" : nil, rail.sentAt(option) != nil ? "sent earlier" : nil].compactMap { $0 }
        return Button { onStage(option.id) } label: {
            HStack(alignment: .top, spacing: 10) {
                Text(label.label).font(.system(size: 12, weight: .bold))
                    .foregroundStyle(staged ? .white : option.isDestructive ? tint : .primary)
                    .padding(.horizontal, 6).frame(minWidth: 22, minHeight: 22)
                    .background(staged ? tint : Color.primary.opacity(dark ? 0.12 : 0.06), in: Capsule())
                    .padding(.top, -1)
                VStack(alignment: .leading, spacing: 2) {
                    (Text(label.title).font(.system(size: 13.5, weight: .medium)).foregroundColor(option.isDestructive ? tint : .primary)
                     + Text(quiet.isEmpty ? "" : Self.quietJoin + quiet.joined(separator: " · ")).font(.system(size: 11.5)).foregroundColor(.secondary))
                        .fixedSize(horizontal: false, vertical: true)
                    if let detail = option.detail {
                        Text(detail).font(.system(size: 12)).foregroundStyle(.secondary).lineSpacing(1.5)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if let key = label.key {
                    Text("\(key)").font(.system(size: 11, design: .monospaced)).foregroundStyle(.secondary).padding(.top, 3)
                }
            }
            .padding(.vertical, 9).padding(.horizontal, 11)
            .background(rowFill(staged: staged, pointed: pointedAt, tint: tint), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(staged ? tint : Color.primary.opacity(dark ? 0.09 : 0.1), lineWidth: staged ? 1.5 : 0.5))
            .padding(.vertical, Self.optionGap / 2)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(locked)
        .opacity(locked ? 0.45 : 1)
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
        if staged { return tint.opacity(dark ? 0.2 : 0.12) }
        if pointed { return dark ? Color.white.opacity(0.09) : Color(white: 0.945) }
        return dark ? Color.white.opacity(0.055) : .white
    }

    private static let placeholder = "Add words, or just pick"

    /// The placeholder is drawn here, in the system's placeholder colour: a plain SwiftUI text field
    /// on macOS draws its own nearly as dark as typed text, and ignores a styled prompt.
    private var field: some View {
        TextField("", text: $bar.message, axis: .vertical)
            .textFieldStyle(.plain)
            .font(.system(size: 13.5))
            .lineLimit(1...6)
            .accessibilityLabel(Self.placeholder)
            .overlay(alignment: .topLeading) {
                if bar.message.isEmpty {
                    Text(Self.placeholder).font(.system(size: 13.5)).foregroundStyle(Color(nsColor: .placeholderTextColor))
                        .allowsHitTesting(false).accessibilityHidden(true)
                }
            }
            .focused($focused)
            .padding(.horizontal, 8).padding(.vertical, 7)
            .frame(minHeight: 34)
            .background(dark ? Color.white.opacity(0.07) : .white, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color.primary.opacity(focused && bar.keyed ? 0.3 : 0.12), lineWidth: 0.5))
            .onSubmit { onReturn() }
            .onExitCommand { if bar.fieldEscCloses { onClose() } else { onMessageEnd() } }
            .onChange(of: bar.message) {
                if bar.message.count > AnnotatorToolbar.Model.messageLimit { bar.message = String(bar.message.prefix(AnnotatorToolbar.Model.messageLimit)) }
                onType()
            }
    }

    private var footer: some View {
        let destructive = rail.stagesDestructive
        let canSend = model.session != nil && !bar.sending
        let fill = bar.notSent || destructive ? Color(nsColor: .systemRed) : Color.accentColor
        return HStack(spacing: 8) {
            if let session = model.session {
                Text("to \(session.title)").font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.tail)
            } else if bar.offer.offersTarget {
                Button("Choose a session", action: onChooseSession).buttonStyle(.link).font(.system(size: 12))
            } else {
                Text("No session to send to").font(.system(size: 12)).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            Button(action: onSend) {
                Group {
                    if bar.sending { ProgressView().controlSize(.small).tint(.white) }
                    else { Text(bar.notSent ? "Not sent" : rail.sendTitle).font(.system(size: 13, weight: .semibold)).lineLimit(1) }
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 12).frame(height: 28)
                .background(canSend ? fill : Color.secondary.opacity(0.4), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!canSend)
            .layoutPriority(1)
            .popover(isPresented: Binding(get: { bar.failure != nil }, set: { if !$0 { bar.failure = nil } }), arrowEdge: .bottom) {
                FailureReason(text: bar.failure ?? "")
            }
            .animation(Anim.spring(0.25 * motion), value: rail.sendTitle)
        }
    }

    private var glass: some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        return shape.fill(.ultraThinMaterial)
            .overlay(shape.fill(Color(white: dark ? 0.14 : 0.965).opacity(0.8)))
            .overlay(shape.inset(by: -0.5).strokeBorder(.black.opacity(dark ? 0.35 : 0.12), lineWidth: 0.5))
    }

    private var entrance: Animation {
        model.shown ? Anim.spring(0.4 * motion, bounce: 0.15) : Anim.spring(0.18 * motion)
    }
}

/// The ✕ in the rail's corner: quiet until pointed at, then on a faint circle.
private struct DismissStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        Hovered(pressed: configuration.isPressed) { configuration.label }
    }

    private struct Hovered<Label: View>: View {
        let pressed: Bool
        @ViewBuilder let label: () -> Label
        @State private var hovered = false
        var body: some View {
            label().background(Circle().fill(Color.primary.opacity(pressed ? 0.14 : hovered ? 0.08 : 0)))
                .onHover { hovered = $0 }
        }
    }
}

/// A height measured inside the rail, the largest reported.
private struct RailHeight: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}
