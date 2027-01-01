import AppKit
import Combine
import SwiftUI

/// The decision rail: the question with its options, what came of the answer, and the message box with Send.
///
/// Each part is a SwiftUI view of its own that stays laid out at its whole height. A move of the rail changes only where
/// the parts are and how much of them shows (`DecisionRailPlaces`), and the window server plays it, so no step of it waits for the app.
@MainActor
final class DecisionRailView: NSView {
    struct Actions {
        var onStage: (String) -> Void = { _ in }
        var onChangeAnswer: () -> Void = {}
        var onKeepAnswer: () -> Void = {}
        /// Opens the picture the agent sent back.
        var onShow: (URL) -> Void = { _ in }
        /// The option the pointer is on, or nil once it is on none of them.
        var onPoint: (String?) -> Void = { _ in }
        var onSend: () -> Void = {}
        var onReturn: () -> Void = {}
        var onMessageEnd: () -> Void = {}
        var onClose: () -> Void = {}
        /// Typing in the field, which takes away a key's light on the picture.
        var onType: () -> Void = {}
        var onChooseSession: () -> Void = {}
        /// A press in the message box beside its words.
        var onFocusField: () -> Void = {}
    }

    static let width: CGFloat = 320
    /// Room around the rail inside its panel for its shadow and its entrance.
    static let padding: CGFloat = 24
    static let cardWidth: CGFloat = width - 2 * side
    /// The space between two options' cards. Each half belongs to the card beside it, so the pointer
    /// passing from one to the next is always on one of them.
    static let optionGap: CGFloat = 6
    /// The message box's second row, which holds Send.
    static let sendRowHeight: CGFloat = 40
    /// One line of the message's words.
    nonisolated static let oneLine: CGFloat = 16
    static let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
    static let side: CGFloat = 14
    static let wordsTop: CGFloat = 10
    static let footTop: CGFloat = 10
    static let footBottom: CGFloat = 14

    /// The grey of the panel's small words. In light the system's secondary grey is under 4.5:1 on white.
    static func quiet(dark: Bool) -> Color { dark ? .secondary : .primary.opacity(0.7) }

    /// The accent colour for words, lighter in dark and darker in light so small ones read well.
    static func accentWords(dark: Bool) -> Color { words(.controlAccentColor, dark: dark, darker: 0.2) }

    /// The red for the words of an option that can't be undone.
    static func destructiveWords(dark: Bool) -> Color { words(.systemRed, dark: dark, darker: 0.5) }

    private static func words(_ color: NSColor, dark: Bool, darker: CGFloat) -> Color {
        let color = color.usingColorSpace(.sRGB) ?? color
        return Color(nsColor: color.blended(withFraction: dark ? 0.4 : darker, of: dark ? .white : .black) ?? color)
    }

    let model: DecisionRailModel
    let bar: AnnotatorToolbar.Model
    let actions: Actions
    var list: DecisionRailModel.Drawn
    var parts = DecisionRailFit.Parts()
    var motion: DecisionRailMotion?
    private var watches: [AnyCancellable] = []

    let shown = RailBox()
    let shade = RailShadow()
    let body = RailBox(clips: true)
    let edge = RailFace(cornerRadius: 14.5)
    let glass = NSHostingView(rootView: RailGlass())
    let question = RailQuestionScroll()
    let document = RailBox()
    let head = RailBox(clips: true)
    let options = RailBox(clips: true)
    let foot = RailBox(clips: true)
    let box: RailMessageBox
    let boxFace = RailFace(cornerRadius: 10)
    let words = RailBox(clips: true)
    let send = RailBox(clips: true)
    let under = RailBox(clips: true)
    private(set) var cards: [DecisionOptionCard] = []

    private let footState: RailPartState<RailFoot.Look>
    let wordsState = RailPartState(DecisionMessageWords.Look(placeholder: "", height: oneLine))
    private let sendState: RailPartState<DecisionSendRow.Look>
    private let underState = RailPartState(DecisionUnderBox.Look())

    var pointedAt: String?
    /// Where the pointer is, in the window, and nil while it is off the panel.
    var pointer: () -> NSPoint? = { nil }
    /// The pointer has come over the rail. The panel does not hear it leave over the clear space beside the rail.
    var pointerCameIn = false
    /// Counts the looks for an option under the pointer, so an older one that waits does nothing.
    var looks = 0
    /// The rail scrolls the question itself while it puts its parts in their places.
    var placesParts = false
    let frames = DecisionRailFrames()
    private var fieldIsFocused = false
    private var updateIsWaiting = false
    /// The parts' words wait until the fold they changed with is on its way.
    private var foldGoesFirst = false
    private var turns = 0
    var moveIsWaiting = false

    override var isFlipped: Bool { true }

    init(model: DecisionRailModel, bar: AnnotatorToolbar.Model, actions: Actions) {
        self.model = model
        self.bar = bar
        self.actions = actions
        list = model.drawn
        footState = RailPartState(RailFoot.Look(model.drawn))
        sendState = RailPartState(Self.sendLook(model, bar))
        box = RailMessageBox()
        super.init(frame: .zero)
        wantsLayer = true
        autoresizingMask = [.width, .height]
        build()
        watch()
        showParts()
        enter(animated: false)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    // MARK: The parts

    private func build() {
        addSubview(shown)
        glass.sizingOptions = []
        glass.safeAreaRegions = []
        glass.setAccessibilityHidden(true)
        for view in [shade, body, edge] { shown.addSubview(view) }
        body.layer?.cornerRadius = 14
        body.layer?.cornerCurve = .continuous
        edge.show(.init(fill: .clear, edge: .black.opacity(0.35), lineWidth: 0.5))
        question.drawsBackground = false
        question.borderType = .noBorder
        question.documentView = document
        question.automaticallyAdjustsContentInsets = false
        question.scrollerStyle = .overlay
        question.horizontalScrollElasticity = .none
        question.contentView.postsBoundsChangedNotifications = true
        for view in [glass, question, box, under] { body.addSubview(view) }
        for view in [head, options, foot] { document.addSubview(view) }
        for view in [boxFace, words, send] { box.addSubview(view) }
        box.onPress = { [weak self] in self?.pressBesideWords() }

        head.addSubview(RailPartHost(RailQuestion(prompt: model.rail.question.prompt), onHeight: { [weak self] in self?.measured(\.head, $0) }))
        foot.addSubview(RailPartHost(RailFoot(state: footState, onShow: actions.onShow, onChange: actions.onChangeAnswer, onKeep: actions.onKeepAnswer),
                                     onHeight: { [weak self] in self?.measured(\.foot, $0) }))
        cards = zip(model.rail.question.options, model.rail.labels).map { option, label in
            DecisionOptionCard(option, label: label, look: look(of: option), onPress: { [actions] in actions.onStage(option.id) },
                               onSize: { [weak self] in self?.moveInLayout() })
        }
        cards.forEach(options.addSubview)
        cards.filter { !list.rail.isFolded || $0.size.isAnswer }.forEach { $0.addWords() }
        addWordsInTurns()
        words.addSubview(RailPartHost(DecisionMessageWords(
            bar: bar, state: wordsState, onReturn: actions.onReturn, onMessageEnd: actions.onMessageEnd, onClose: actions.onClose, onType: actions.onType,
            onFocus: { [weak self] in self?.fieldIsFocused = $0; self?.showBox() }, onHeight: { [weak self] in self?.measured(\.words, $0) },
            onPressBeside: { [weak self] in self?.pressBesideWords() })))
        send.addSubview(RailPartHost(DecisionSendRow(
            state: sendState, onSend: actions.onSend, onChooseSession: actions.onChooseSession,
            onFailureRead: { [bar] in bar.failure = nil }, onPressBeside: { [weak self] in self?.pressBesideWords() })))
    }

    /// The options that are folded away get their words after the rail's first frame, one a turn, so it shows no later for them.
    private func addWordsInTurns() {
        guard cards.contains(where: { !$0.hasWords }) else { return }
        AfterCommit.inTurn { [weak self] in
            guard let self else { return }
            cards.first { !$0.hasWords }?.addWords()
            addWordsInTurns()
        }
    }

    private func pressBesideWords() {
        if !(fieldIsFocused && bar.keyed) { actions.onFocusField() }
    }

    private func measured(_ part: WritableKeyPath<DecisionRailFit.Parts, CGFloat>, _ height: CGFloat) {
        guard parts[keyPath: part] != height else { return }
        parts[keyPath: part] = height
        moveInLayout()
    }

    // MARK: What the parts show

    private func watch() {
        model.$drawn.dropFirst().sink { [weak self] in self?.listChanges(to: $0) }.store(in: &watches)
        model.$isSwapping.dropFirst().removeDuplicates().sink { [weak self] in self?.dim($0) }.store(in: &watches)
        model.$shown.dropFirst().removeDuplicates().sink { [weak self] _ in
            DispatchQueue.main.async { self?.enter(animated: true) }
        }.store(in: &watches)
        model.$pulses.dropFirst().sink { [weak self] _ in self?.pulse() }.store(in: &watches)
        model.$room.dropFirst().removeDuplicates().sink { [weak self] _ in self?.moveInLayout() }.store(in: &watches)
        model.place.$pictureTop.dropFirst().removeDuplicates().sink { [weak self] in self?.place(pictureTop: $0) }.store(in: &watches)
        NotificationCenter.default.publisher(for: NSView.boundsDidChangeNotification, object: question.contentView).sink { [weak self] _ in
            if let self, !placesParts { lookAgain() }
        }.store(in: &watches)
        model.objectWillChange.merge(with: bar.objectWillChange).sink { [weak self] _ in self?.update() }.store(in: &watches)
    }

    /// Shows what the model holds once this turn has changed it.
    private func update() {
        guard !updateIsWaiting else { return }
        updateIsWaiting = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            updateIsWaiting = false
            if !foldGoesFirst { showParts() }
        }
    }

    private func showParts() {
        turns += 1
        showBox()
        showFoot()
        cards.forEach(show)
    }

    private func look(of option: Decision.Option) -> DecisionOptionLook {
        DecisionOptionLook(option, in: list.rail, now: model.now, isPointedAt: pointedAt == option.id)
    }

    /// The words of a card that folds away change once it is gone, or SwiftUI would draw them at each step of the fold.
    func show(_ card: DecisionOptionCard) {
        let look = look(of: card.option), isMoving = motion?.isMoving(at: CACurrentMediaTime()) == true
        card.show(look, wordsWait: isMoving && look.isFolded && !look.isAnswer)
    }

    private func showFoot() { footState.show(RailFoot.Look(list)) }

    private func showBox() {
        let rail = model.rail
        sendState.show(Self.sendLook(model, bar))
        wordsState.show(.init(placeholder: rail.answer == nil ? "Add a message (optional)" : "Add a follow-up", height: wordsState.value.height))
        let goesWithSend = rail.answer == nil || model.drawingIsNew
        underState.show(.init(chip: goesWithSend ? DecisionRail.chip(marks: model.marks, comments: model.comments) : nil, hint: model.hint))
        if underState.value != .init(), under.subviews.isEmpty {
            under.addSubview(RailPartHost(DecisionUnderBox(state: underState), onHeight: { [weak self] in self?.measured(\.under, $0) }))
        }
        let isDark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        boxFace.show(.init(fill: isDark ? .white.opacity(0.07) : .white, edge: .primary.opacity(fieldIsFocused && bar.keyed ? 0.3 : 0.12), lineWidth: 0.5))
    }

    private static func sendLook(_ model: DecisionRailModel, _ bar: AnnotatorToolbar.Model) -> DecisionSendRow.Look {
        let rail = model.rail
        let isWarning = bar.notSent || rail.stagesDestructive
        let hasNew = bar.sending || bar.notSent || rail.answer == nil
            || rail.returnPress(hasWords: bar.sentMessage != nil, hasDrawing: model.drawingIsNew) != .nothing
        let isReady = model.hasSession && hasNew
        return .init(face: bar.sending ? .sending : .title(bar.notSent ? "Not sent" : rail.sendTitle),
                     button: !isReady ? .quiet : isWarning ? .warning : .ready, enabled: isReady && !bar.sending,
                     hasSession: model.hasSession, offersTarget: bar.offer.offersTarget, failure: bar.failure)
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        showBox()
    }

    // MARK: The moves

    private func listChanges(to next: DecisionRailModel.Drawn) {
        let before = list
        list = next
        let folds = before.rail.isFolded != next.rail.isFolded
        let keepsHeights = before.rail.answer == next.rail.answer && before.progress == next.progress
        guard folds, keepsHeights, motion != nil, Settings.shared.motionScale > 0 else {
            foldGoesFirst = false
            showFoot()
            cards.forEach(show)
            return moveInLayout()
        }
        if cards.contains(where: { !$0.hasWords }) {
            cards.forEach { $0.addWords() }
            layoutSubtreeIfNeeded()
        }
        move(from: DecisionRailFrames.press)
        foldGoesFirst = true
        turns += 1
        let turn = turns
        let steps: [@MainActor () -> Void] = [{ [weak self] in self?.showBox() }, { [weak self] in self?.showFoot() }]
            + cards.map { card in { [weak self] in self?.show(card) } }
        AfterCommit.inTurn { [weak self] in self?.showInTurns(steps[...], turn: turn) }
    }

    /// One part a turn, so no turn is longer than a refresh while Send's words move. Anything else that changes shows every part at once.
    private func showInTurns(_ steps: ArraySlice<@MainActor () -> Void>, turn: Int) {
        guard turn == turns else { return }
        foldGoesFirst = false
        guard let step = steps.first else { return }
        step()
        AfterCommit.inTurn { [weak self] in self?.showInTurns(steps.dropFirst(), turn: turn) }
    }

    /// Waits for the layout before the next commit, so the heights of every part that changed go in one move.
    private func moveInLayout() {
        moveIsWaiting = true
        needsLayout = true
    }

    override func layout() {
        super.layout()
        guard moveIsWaiting || shown.frame != bounds else { return }
        move()
    }
}

/// Draws its scroll bar over the cards, whatever the Mac's setting and whenever that changes. A bar beside them would cut them off.
final class RailQuestionScroll: NSScrollView {
    override var scrollerStyle: NSScroller.Style {
        get { .overlay }
        set { super.scrollerStyle = .overlay }
    }
}

/// The message box. A press on it beside the words is for the words.
final class RailMessageBox: RailBox {
    var onPress: (() -> Void)?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { onPress?() }
}

private struct RailQuestion: View {
    let prompt: String

    var body: some View {
        Text(prompt).font(.system(size: 14.5, weight: .semibold)).lineSpacing(1.5)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, 15)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct RailFoot: View {
    struct Look: Equatable {
        let isAnswered: Bool
        let isChanging: Bool
        let progress: DecisionProgress?

        init(_ list: DecisionRailModel.Drawn) {
            isAnswered = list.rail.answer != nil
            isChanging = list.rail.isChanging
            progress = list.progress
        }
    }

    @ObservedObject var state: RailPartState<Look>
    let onShow: (URL) -> Void
    let onChange: () -> Void
    let onKeep: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if state.value.isAnswered {
                DecisionAnswerFoot(isChanging: state.value.isChanging, progress: state.value.progress, onShow: onShow, onChange: onChange, onKeep: onKeep)
                    .transition(.opacity)
            }
        }
        .animation(Settings.shared.motionScale > 0 ? Anim.spring(Settings.shared.motionUI.relayoutDuration) : nil, value: state.value)
        .padding(.bottom, 9)
    }
}
