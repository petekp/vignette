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
    let onSend: () -> Void
    let onDismiss: () -> Void
    let onReturn: () -> Void
    let onMessageEnd: () -> Void
    let onClose: () -> Void
    @FocusState private var focused: Bool
    @State private var sayOpen = false
    @Environment(\.colorScheme) private var colorScheme

    static let width: CGFloat = 300
    /// Room around the rail inside its panel for its shadow and its entrance.
    static let padding: CGFloat = 24
    static let sayLines = 3

    private var rail: DecisionRail { model.rail }
    private var card: DecisionCard { rail.card }
    private var motion: Double { Settings.shared.motionScale }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
                .padding(.horizontal, 14).padding(.vertical, 10)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    if let note = card.note {
                        Text("Your note: \(note)").font(.system(size: 12)).foregroundStyle(.secondary)
                    }
                    if let say = card.say { sayText(say) }
                    Text(rail.question.prompt).font(.system(size: 14.5, weight: .medium))
                        .fixedSize(horizontal: false, vertical: true)
                    options
                }
                .padding(.horizontal, 14).padding(.vertical, 12)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            Divider()
            VStack(alignment: .leading, spacing: 8) {
                field
                if let chip = DecisionRail.chip(marks: model.marks, comments: model.comments) {
                    Text(chip).font(.system(size: 11.5)).padding(.horizontal, 7).padding(.vertical, 3)
                        .background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                }
                footer
                if let hint = model.hint {
                    Text(hint).font(.system(size: 11.5)).foregroundStyle(Color(nsColor: .systemRed))
                        .transition(.opacity.animation(Anim.spring(0.2 * motion)))
                }
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
        }
        .frame(width: Self.width)
        .frame(maxHeight: .infinity, alignment: .top)
        .background { glass }
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .shadow(color: .black.opacity(0.3), radius: 14, y: 6)
        .padding(Self.padding)
        // In: slides a little from the picture and settles on a spring. Out: a short fade back.
        .opacity(model.shown ? 1 : 0)
        .offset(x: model.shown ? 0 : -10)
        .animation(entrance, value: model.shown)
        .onChange(of: bar.messageAsks) { focused = true }
    }

    private var header: some View {
        HStack(spacing: 7) {
            if let session = model.session {
                AgentLogo(client: session.client, template: false).frame(width: 14, height: 14)
                Text(session.title).font(.system(size: 12, weight: .medium)).lineLimit(1)
                Text(session.folder).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
            } else {
                Text("No session to send to").font(.system(size: 12)).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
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
        VStack(spacing: 6) {
            ForEach(Array(rail.question.options.enumerated()), id: \.element.id) { index, option in
                optionRow(option, number: index + 1)
            }
        }
        .keyframeAnimator(initialValue: CGFloat(1), trigger: model.pulses) { content, scale in
            content.scaleEffect(scale, anchor: .leading)
        } keyframes: { _ in
            SpringKeyframe(motion > 0 ? 1.025 : 1, duration: 0.12 * max(motion, 0.01))
            SpringKeyframe(1, duration: 0.3 * max(motion, 0.01), spring: .bouncy)
        }
    }

    private func optionRow(_ option: Decision.Option, number: Int) -> some View {
        let staged = rail.staged.contains(option.id)
        let locked = rail.isLocked(option)
        let red = Color(nsColor: .systemRed)
        let several = rail.question.kind == .multi
        return Button { onStage(option.id) } label: {
            HStack(alignment: .top, spacing: 9) {
                Image(systemName: several ? (staged ? "checkmark.square.fill" : "square") : (staged ? "largecircle.fill.circle" : "circle"))
                    .font(.system(size: 13)).foregroundStyle(staged ? (option.isDestructive ? red : Color.accentColor) : .secondary)
                    .padding(.top, 1)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        if option.isDestructive { Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 11)).foregroundStyle(red) }
                        Text(option.title).font(.system(size: 13.5)).foregroundStyle(option.isDestructive ? red : .primary)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 4)
                        Text("\(number)").font(.system(size: 11, design: .monospaced)).foregroundStyle(.tertiary)
                    }
                    if let detail = option.detail {
                        Text(detail).font(.system(size: 11.5)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    HStack(spacing: 6) {
                        if option.recommended {
                            Text("Recommended").font(.system(size: 10.5, weight: .medium)).foregroundStyle(Color(nsColor: .systemGreen))
                                .padding(.horizontal, 5).padding(.vertical, 1)
                                .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Color(nsColor: .systemGreen).opacity(0.5), lineWidth: 0.5))
                        }
                        if let sent = rail.sentAt(option) {
                            Text("Sent \(sent.formatted(date: .omitted, time: .shortened))").font(.system(size: 10.5)).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .padding(.vertical, 7).padding(.horizontal, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(rowFill(staged: staged, destructive: option.isDestructive), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(staged ? (option.isDestructive ? red : Color.accentColor).opacity(0.6) : Color.primary.opacity(0.12), lineWidth: staged ? 1 : 0.5))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(locked)
        .opacity(locked ? 0.55 : 1)
        .animation(Anim.spring(0.2 * motion), value: staged)
    }

    private func rowFill(staged: Bool, destructive: Bool) -> Color {
        guard staged else { return colorScheme == .dark ? Color.white.opacity(0.06) : .white }
        return (destructive ? Color(nsColor: .systemRed) : Color.accentColor).opacity(0.12)
    }

    private var field: some View {
        TextField("Add a message", text: $bar.message, axis: .vertical)
            .textFieldStyle(.plain)
            .font(.system(size: 13.5))
            .lineLimit(1...6)
            .focused($focused)
            .padding(.horizontal, 8).padding(.vertical, 7)
            .frame(minHeight: 34)
            .background(colorScheme == .dark ? Color.white.opacity(0.06) : .white, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color.primary.opacity(focused && bar.keyed ? 0.3 : 0.12), lineWidth: 0.5))
            .onSubmit { onReturn() }
            .onExitCommand { if bar.fieldEscCloses { onClose() } else { onMessageEnd() } }
            .onChange(of: bar.message) {
                if bar.message.count > AnnotatorToolbar.Model.messageLimit { bar.message = String(bar.message.prefix(AnnotatorToolbar.Model.messageLimit)) }
            }
    }

    private var footer: some View {
        let destructive = rail.stagesDestructive
        let canSend = model.session != nil && !bar.sending
        let fill = bar.notSent || destructive ? Color(nsColor: .systemRed) : Color.accentColor
        return VStack(alignment: .trailing, spacing: 4) {
            HStack {
                Button("Dismiss", action: onDismiss).controlSize(.regular)
                Spacer()
                Button(action: onSend) {
                    Group {
                        if bar.sending { ProgressView().controlSize(.small).tint(.white) }
                        else { Text(bar.notSent ? "Not sent" : rail.sendTitle).font(.system(size: 12.5, weight: .semibold)).lineLimit(1) }
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12).frame(height: 28)
                    .background(canSend ? fill : Color.secondary.opacity(0.4), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(!canSend)
                .popover(isPresented: Binding(get: { bar.failure != nil }, set: { if !$0 { bar.failure = nil } }), arrowEdge: .bottom) {
                    FailureReason(text: bar.failure ?? "")
                }
                .animation(Anim.spring(0.25 * motion), value: rail.sendTitle)
            }
            if let session = model.session {
                Text("to \(session.title)").font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
            }
        }
    }

    private var glass: some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        let dark = colorScheme == .dark
        return shape.fill(.ultraThinMaterial)
            .overlay(shape.fill(Color(white: dark ? 0.14 : 0.965).opacity(0.8)))
            .overlay(shape.inset(by: -0.5).strokeBorder(.black.opacity(dark ? 0.35 : 0.12), lineWidth: 0.5))
    }

    private var entrance: Animation {
        model.shown ? Anim.spring(0.4 * motion, bounce: 0.15) : Anim.spring(0.18 * motion)
    }
}
