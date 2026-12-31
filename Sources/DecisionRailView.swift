import SwiftUI

struct DecisionRailView: View {
    @ObservedObject var model: DecisionRailModel
    @ObservedObject var bar: AnnotatorToolbar.Model
    let onStage: (String) -> Void
    let onChangeAnswer: () -> Void
    let onKeepAnswer: () -> Void
    /// Opens the picture the agent sent back.
    let onShow: (URL) -> Void
    /// The option the pointer is on, or nil once it is on none of them.
    let onPoint: (String?) -> Void
    let onSend: () -> Void
    let onReturn: () -> Void
    let onMessageEnd: () -> Void
    let onClose: () -> Void
    /// Typing in the field, which takes away a key's light on the picture.
    let onType: () -> Void
    let onChooseSession: () -> Void
    /// A press in the message box beside its words.
    let onFocusField: () -> Void
    @FocusState private var focused: Bool
    @State private var parts = DecisionRailFit.Parts()
    /// The heights drawn, which move to each new fit on a spring. Nil until every part is measured.
    @State private var fit: DecisionRailFit?
    @Environment(\.colorScheme) private var colorScheme

    static let width: CGFloat = 320
    /// Room around the rail inside its panel for its shadow and its entrance.
    static let padding: CGFloat = 24
    /// The space between two options' cards. Each half belongs to the card beside it, so the pointer
    /// passing from one to the next is always on one of them.
    static let optionGap: CGFloat = 6
    /// The message box's second row, which holds Send.
    static let sendRowHeight: CGFloat = 40
    /// One line of the message's words.
    nonisolated static let oneLine: CGFloat = 16
    private static let wordsTop: CGFloat = 10
    static let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
    private static let footTop: CGFloat = 10
    private static let footBottom: CGFloat = 14

    private var rail: DecisionRail { model.rail }
    private var list: DecisionRailModel.Drawn { model.drawn }
    private var motion: Double { Settings.shared.motionScale }
    private var dark: Bool { colorScheme == .dark }
    private var quiet: Color { Self.quiet(dark: dark) }

    /// The grey of the panel's small words. In light the system's secondary grey is under 4.5:1 on white.
    static func quiet(dark: Bool) -> Color { dark ? .secondary : .primary.opacity(0.7) }

    /// The heights the parts are going to, nil until they are measured.
    private var wanted: DecisionRailFit? {
        guard parts.isMeasured else { return nil }
        return DecisionRailFit(parts, fixed: Self.footTop + Self.wordsTop + Self.sendRowHeight + Self.footBottom,
                               oneLine: Self.oneLine, room: model.room)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    head.modifier(Slot(height: fit?.head) { parts.head = $0 })
                    options.padding(.top, 10).modifier(Slot(height: fit?.options) { parts.options = $0 })
                        .coordinateSpace(.named(OpenArea.list))
                    answerFoot.padding(.bottom, 9).modifier(Slot(height: fit?.foot) { parts.foot = $0 })
                }
                .padding(.horizontal, 14)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollIndicators(fit?.questionScrolls == true ? .automatic : .never)
            .modifier(MovingHeight(height: fit?.shownQuestion))
            VStack(alignment: .leading, spacing: 0) {
                messageBox
                underBox.modifier(Slot(height: fit?.under) { parts.under = $0 })
            }
            .padding(.horizontal, 14).padding(.top, Self.footTop).padding(.bottom, Self.footBottom)
        }
        .frame(width: Self.width)
        .background { glass }
        .clipShape(Self.shape)
        .overlay { Self.shape.inset(by: -0.5).strokeBorder(.black.opacity(0.35), lineWidth: 0.5).allowsHitTesting(false) }
        .shadow(color: .black.opacity(0.3), radius: 14, y: 6)
        .modifier(BesidePicture(place: model.place, height: fit?.height ?? 0, room: model.room))
        .padding(Self.padding)
        .frame(maxHeight: .infinity, alignment: .top)
        // In: slides a little from the picture and settles on a spring. Out: a short fade back.
        .opacity(model.shown ? 1 : 0)
        .offset(x: model.shown ? 0 : -10)
        .animation(entrance, value: model.shown)
        // The rail's view outlives its card, and focus it took then would leave the bar's own field without any.
        .onChange(of: bar.messageAsks) { if bar.decides { focused = true } }
        .onChange(of: wanted, initial: true) {
            guard let wanted, wanted != fit else { return }
            if fit == nil {
                fit = wanted
            } else {
                model.frames.start()
                withAnimation(Anim.spring(Settings.shared.motionUI.relayoutDuration), completionCriteria: .removed) { fit = wanted } completion: { [frames = model.frames] in
                    frames.end()
                }
            }
            model.naturalHeight = wanted.natural
        }
    }

    private var head: some View {
        Text(rail.question.prompt).font(.system(size: 14.5, weight: .semibold)).lineSpacing(1.5)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, 15)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var options: some View {
        DecisionOptions(rail: list.rail, pulses: model.pulses, age: list.rail.answer?.age(now: model.now), onStage: onStage, onPoint: onPoint)
            .equatable()
            .animation(foldAnimation, value: folding)
            .modifier(FaintWhileSwapping(isSwapping: model.isSwapping))
    }

    private var answerFoot: some View {
        VStack(alignment: .leading, spacing: 0) {
            if list.rail.answer != nil {
                DecisionAnswerFoot(isChanging: list.rail.isChanging, progress: list.progress, onShow: onShow,
                                   onChange: onChangeAnswer, onKeep: onKeepAnswer)
                    .transition(.opacity)
            }
        }
        .animation(foldAnimation, value: folding)
        .modifier(FaintWhileSwapping(isSwapping: model.isSwapping))
    }

    /// Nil with Reduce Motion, where the list changes at once while it is faint.
    private var foldAnimation: Animation? {
        motion > 0 ? Anim.spring(Settings.shared.motionUI.relayoutDuration) : nil
    }

    private var folding: Folding { Folding(folded: list.rail.isFolded, answered: list.rail.answer != nil, progress: list.progress) }

    /// What the options' part opens, closes and changes its lines with.
    private struct Folding: Equatable {
        let folded: Bool
        let answered: Bool
        let progress: DecisionProgress?
    }

    /// The words over a row that holds Send, so no word runs under it. The words are laid out at the
    /// height they are going to, and the box uncovers them: a text field shorter than its text scrolls
    /// to its caret, and the text would jump up a line and back.
    private var messageBox: some View {
        VStack(spacing: 0) {
            ScrollView {
                MessageTextField(placeholder: rail.answer == nil ? "Add a message (optional)" : "Add a follow-up", text: $bar.message, font: .system(size: 13.5), focused: focused,
                                 leaves: bar.messageLeaves)
                    .focused($focused)
                    .onSubmit { onReturn() }
                    .onExitCommand { if bar.fieldEscCloses { onClose() } else { onMessageEnd() } }
                    .onChange(of: bar.message) {
                        bar.cutMessageToLimit()
                        onType()
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 10.5)
                    .background(ScrollBarOverWords())
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { parts.words = max($0, Self.oneLine) }
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollTargetBehavior(WholeLines())
            .frame(height: fit?.words ?? Self.oneLine)
            .transaction { $0.animation = nil }
            .modifier(MovingHeight(height: fit?.words ?? Self.oneLine))
            .clipped()
            .padding(.top, Self.wordsTop)
            sendRow
        }
        .background {
            RoundedRectangle(cornerRadius: 10, style: .continuous).fill(dark ? Color.white.opacity(0.07) : .white)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0).onChanged { _ in if !(focused && bar.keyed) { onFocusField() } })
        }
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
            .strokeBorder(Color.primary.opacity(focused && bar.keyed ? 0.3 : 0.12), lineWidth: 0.5).allowsHitTesting(false))
    }

    private var sendRow: some View {
        HStack(spacing: 8) {
            if !model.hasSession {
                Group {
                    if bar.offer.offersTarget {
                        Button("Choose a session", action: onChooseSession).buttonStyle(.link)
                    } else {
                        Text("No session to send to").foregroundStyle(quiet)
                    }
                }
                .font(.system(size: 12)).fixedSize().padding(.leading, 4)
            }
            Spacer(minLength: 0)
            sendButton
        }
        .padding(6)
        .frame(height: Self.sendRowHeight)
    }

    private var sendButton: some View {
        let isWarning = bar.notSent || rail.stagesDestructive
        let hasNew = bar.sending || bar.notSent || rail.answer == nil
            || rail.returnPress(hasWords: bar.sentMessage != nil, hasDrawing: model.drawingIsNew) != .nothing
        let isReady = model.hasSession && hasNew
        return DecisionSendButton(face: bar.sending ? .sending : .title(bar.notSent ? "Not sent" : rail.sendTitle),
                                  look: !isReady ? .quiet : isWarning ? .warning : .ready,
                                  enabled: isReady && !bar.sending, action: onSend)
        .popover(isPresented: Binding(get: { bar.failure != nil }, set: { if !$0 { bar.failure = nil } }), arrowEdge: .bottom) {
            FailureReason(text: bar.failure ?? "")
        }
    }

    /// What goes with Send, and why Return did not send.
    private var underBox: some View {
        VStack(alignment: .leading, spacing: 0) {
            let goesWithSend = rail.answer == nil || model.drawingIsNew
            if goesWithSend, let chip = DecisionRail.chip(marks: model.marks, comments: model.comments) {
                Text(chip).foregroundStyle(quiet).padding(.top, 8)
            }
            if let hint = model.hint {
                Text(hint).foregroundStyle(Color(nsColor: .systemRed)).padding(.top, 8)
                    .fixedSize(horizontal: false, vertical: true)
                    .transition(.opacity.animation(Anim.spring(0.2 * motion)))
            }
        }
        .font(.system(size: 11.5))
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var glass: some View {
        Self.shape.fill(.ultraThinMaterial)
            .overlay(GlassShadeFill(Self.shape, atLeast: 0.8, light: 0.965))
    }

    private var entrance: Animation {
        model.shown ? Anim.spring(0.4 * motion, bounce: 0.15) : Anim.spring(0.18 * motion)
    }
}

/// A scroll of the message's words comes to rest on a whole line.
private struct WholeLines: ScrollTargetBehavior {
    func updateTarget(_ target: inout ScrollTarget, context: TargetContext) {
        target.rect.origin.y = (target.rect.minY / DecisionRailView.oneLine).rounded() * DecisionRailView.oneLine
    }
}

/// Draws the scroll bar of the scroll view it is in over the words. A bar beside them, as macOS shows with a
/// mouse connected, makes the field narrower, and macOS 15 then cuts off the end of each line being edited.
private struct ScrollBarOverWords: NSViewRepresentable {
    final class Finder: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            enclosingScrollView?.scrollerStyle = .overlay
        }
    }

    func makeNSView(context: Context) -> Finder { Finder() }
    func updateNSView(_ view: Finder, context: Context) { view.enclosingScrollView?.scrollerStyle = .overlay }
}

private struct FaintWhileSwapping: ViewModifier {
    let isSwapping: Bool

    func body(content: Content) -> some View {
        content.opacity(isSwapping ? SendTitleMotion.swap : 1)
            .animation(Anim.spring((isSwapping ? DecisionRailModel.swapFade : 0.15) * Settings.shared.fadeScale), value: isSwapping)
    }
}

/// Lays its content out again at each step of `height`'s way. SwiftUI's own `frame(height:)` is laid out once,
/// and each piece in it then moves by itself, a text field at once.
private struct MovingHeight: ViewModifier, Animatable {
    let isSet: Bool
    var height: CGFloat

    init(height: CGFloat?) {
        isSet = height != nil
        self.height = height ?? 0
    }

    nonisolated var animatableData: CGFloat {
        get { height }
        set { height = newValue }
    }

    func body(content: Content) -> some View {
        content.frame(height: isSet ? max(0, height) : nil, alignment: .top)
    }
}

/// Gives a part of the rail `height`, which SwiftUI animates, and reports the height it takes by
/// itself. The part never changes size on the way: the slot uncovers it.
private struct Slot: ViewModifier {
    let height: CGFloat?
    let onNatural: (CGFloat) -> Void

    func body(content: Content) -> some View {
        content
            .fixedSize(horizontal: false, vertical: true)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { onNatural($0) }
            .modifier(MovingHeight(height: height))
            .clipped()
    }
}

/// Puts the rail's top at the picture's top, and higher when the rail would reach past the screen's foot.
private struct BesidePicture: ViewModifier {
    @ObservedObject var place: DecisionRailPlace
    let height: CGFloat
    let room: CGFloat

    func body(content: Content) -> some View {
        content.modifier(RailTop(height: height, pictureTop: place.pictureTop, room: room))
    }
}

/// Reads the place from the rail's height as it grows, so its foot stops at the margin as its top starts to rise.
private struct RailTop: ViewModifier, Animatable {
    var height: CGFloat
    let pictureTop: CGFloat
    let room: CGFloat

    nonisolated var animatableData: CGFloat {
        get { height }
        set { height = newValue }
    }

    func body(content: Content) -> some View {
        content.offset(y: DecisionRailFit.top(height: height, pictureTop: pictureTop, room: room))
    }
}
