import AppKit
import SwiftUI

/// The stack rests on the Return key: a press drops its cards and closes the gaps between them, and they
/// spring back as the key comes up (`docs/rules/stack.md`). Each card watches this and not `StackModel`,
/// so a press never lays the column out.
@MainActor
final class StackSqueeze: ObservableObject {
    /// What a press asks of the column.
    struct Column {
        /// Each card's number, counted up from the lowest card in view.
        let numbers: [UUID: Int]
        /// The cards in view and the next two past either end, since a press can drop those into view.
        let inView: () -> Set<UUID>
        /// The cards in view change only with this.
        let viewPlace: () -> ViewPlace
        let holdHover: (TimeInterval) -> Void
    }

    struct ViewPlace: Equatable {
        let scroll: CGFloat
        let widthScale: CGFloat
        let slots: Int
    }

    /// A tap shorter than this still shows.
    private static let shortestPress: TimeInterval = 0.07
    /// How long after the key comes up the pointer's hover waits for the cards.
    private static let settle: TimeInterval = 0.6
    private static let returnKeys: [CGKeyCode] = [36, 76]

    @Published private(set) var isDown = false
    /// The cards the press moved. One that joins the column later stays at rest.
    private var numbers: [UUID: Int] = [:]
    private var column: Column?
    /// The cards that are drawn pressed, and the view they were chosen for. Posing a card costs the press's first
    /// frame whether or not it is in sight, so the rest stay as they were until the view comes near them.
    private var posed: (cards: Set<UUID>, viewPlace: ViewPlace)?
    /// Any other card takes its new pose at once, out of sight, with no spring to run.
    private var springing: Set<UUID> = []
    /// How each card was drawn in the last frame, for a flight or a peel that starts there. No entry is at rest.
    private(set) var drawn: [UUID: SqueezePose] = [:]
    var isReturnDown: () -> Bool = {
        returnKeys.contains { CGEventSource.keyState(.combinedSessionState, key: $0) || CGEventSource.keyState(.hidSystemState, key: $0) }
    }
    private var pressedAt: TimeInterval = 0
    private var watch: Timer?
    private var repeats: Any?

    func press(_ column: Column) {
        pressedAt = CACurrentMediaTime()
        guard !isDown else { return }
        numbers = column.numbers
        self.column = column
        posed = nil
        isDown = true
        column.holdHover(Self.settle)
        takeRepeats()
        // The key can come up in another window or app, so its state is read rather than its event awaited.
        let watch = Timer(timeInterval: 1.0 / 120, repeats: true) { [weak self] timer in
            MainActor.assumeIsolated {
                guard let self else { return timer.invalidate() }
                column.holdHover(Self.settle)
                self.poseCardsComingIntoView()
                guard CACurrentMediaTime() - self.pressedAt >= Self.shortestPress, !self.isReturnDown() else { return }
                timer.invalidate()
                self.springing = column.inView()
                self.column = nil
                self.posed = nil
                self.isDown = false
            }
        }
        RunLoop.main.add(watch, forMode: .common)
        self.watch = watch
    }

    /// The press's repeats go to whichever window has the keys by then, and in the editor a Return is Done.
    /// They can still be queued when the key is seen to be up, so they are taken until its next event.
    private func takeRepeats() {
        guard repeats == nil else { return }
        repeats = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp]) { [weak self] event in
            guard let self, Self.returnKeys.contains(event.keyCode) else { return event }
            if event.type == .keyDown, event.isARepeat { return nil }
            if let repeats { NSEvent.removeMonitor(repeats) }
            repeats = nil
            return event
        }
    }

    /// Chosen as the first card is drawn, not as the key goes down: opening a card narrows the stack in the same
    /// turn as the press, and brings others into view.
    private func posedCards() -> Set<UUID> {
        if let posed { return posed.cards }
        guard let column else { return [] }
        let cards = column.inView()
        posed = (cards, column.viewPlace())
        springing = cards
        return cards
    }

    private func poseCardsComingIntoView() {
        guard let column, let posed, posed.viewPlace != column.viewPlace() else { return }
        let cards = posed.cards.union(column.inView())
        self.posed = (cards, column.viewPlace())
        if cards != posed.cards { objectWillChange.send() }
    }

    fileprivate func pose(of card: UUID, inSlot: Bool, ui: UITweaks) -> SqueezePose {
        guard isDown, inSlot, let number = numbers[card], posedCards().contains(card) else { return SqueezePose() }
        let depth = ui.returnDepth, dark = 0.1 * min(depth, 1)
        guard Settings.shared.motionScale > 0 else { return SqueezePose(dark: Settings.shared.fadeScale > 0 ? dark : 0) }
        return SqueezePose(drop: depth * SqueezeCurve.drop(number), press: depth, dark: dark)
    }

    fileprivate func spring(of card: UUID, ui: UITweaks) -> Animation? {
        guard springing.contains(card), let number = numbers[card] else { return nil }
        let motion = Settings.shared.motionScale, speed = SqueezeCurve.speed(number, down: isDown)
        guard motion > 0 else { return Anim.spring(Settings.shared.fadeScale / speed) }
        return Anim.spring(motion / speed, bounce: SqueezeCurve.bounce(down: isDown, ui: ui))
    }

    fileprivate func drew(_ pose: SqueezePose?, on card: UUID) {
        drawn[card] = pose == SqueezePose() ? nil : pose
    }
}

/// How far down a card is drawn: its drop in points, how hard it is pressed (1 at the depth it was tuned
/// at), which shrinks it and tightens its shadow, and how dark it is.
struct SqueezePose: Equatable {
    var drop = 0.0
    var press = 0.0
    var dark = 0.0

    var scale: Double { 1 - 0.012 * press }
    private var tightness: Double { min(max(press, 0), 1) }
    var shadowRadius: Double { 1 - 0.6 * tightness }
    var shadowY: Double { 1 - 0.7 * tightness }
    var shade: Double { min(max(dark, 0), 1) }

    /// `slot` as a card in it is drawn, in screen coordinates.
    func frame(in slot: NSRect) -> NSRect {
        slot.insetBy(dx: slot.width * (1 - scale) / 2, dy: slot.height * (1 - scale) / 2).offsetBy(dx: 0, dy: -drop)
    }

    fileprivate var animatable: AnimatablePair<Double, AnimatablePair<Double, Double>> {
        get { AnimatablePair(drop, AnimatablePair(press, dark)) }
        set { (drop, press, dark) = (newValue.first, newValue.second.first, newValue.second.second) }
    }
}

enum SqueezeCurve {
    /// Even steps, so every gap closes by the same amount.
    static func drop(_ number: Int) -> Double { 5 + 4.2 * Double(number) }
    /// The spring's cycles a second. Each card is slower than the one below it, by even steps up to the
    /// fourth and by less and less above it: with even steps all the way, a long column's cards would
    /// overlap on their way up.
    static func speed(_ number: Int, down: Bool) -> Double {
        let ratio = 0.6, slower = number <= 3 ? Double(number) : 3 + ratio * (1 - pow(ratio, Double(number - 3))) / (1 - ratio)
        return (down ? 8.6 : 5) - 0.55 * slower
    }
    static func bounce(down: Bool, ui: UITweaks) -> Double { down ? 0.08 : 0.05 + 0.62 * ui.returnBounce }
}

extension View {
    /// The card's picture, clipped, with the shadow it casts and the shade a press puts on it.
    func squeezedPicture(_ card: UUID, inSlot: Bool, by squeeze: StackSqueeze, ui: UITweaks) -> some View {
        modifier(Squeezed(squeeze: squeeze, card: card, inSlot: inSlot, ui: ui, draws: .picture))
    }

    /// The whole card, dropped and shrunk.
    func squeezedPlace(_ card: UUID, inSlot: Bool, by squeeze: StackSqueeze, ui: UITweaks) -> some View {
        modifier(Squeezed(squeeze: squeeze, card: card, inSlot: inSlot, ui: ui, draws: .place))
            .onDisappear { squeeze.drew(nil, on: card) }
    }
}

private struct Squeezed: ViewModifier {
    enum Part { case picture, place }

    @ObservedObject var squeeze: StackSqueeze
    let card: UUID
    let inSlot: Bool
    let ui: UITweaks
    let draws: Part

    func body(content: Content) -> some View {
        let pose = squeeze.pose(of: card, inSlot: inSlot, ui: ui), spring = squeeze.spring(of: card, ui: ui)
        // On this modifier's own values only. Opening a card turns animations off in the same turn as the press.
        content.transaction {
            $0.animation = spring
            $0.disablesAnimations = false
        } body: {
            switch draws {
            case .picture: $0.modifier(DrawnPicture(pose: pose, ui: ui))
            case .place: $0.modifier(DrawnPlace(pose: pose, card: card, squeeze: squeeze))
            }
        }
    }
}

private struct DrawnPicture: ViewModifier, Animatable {
    var pose: SqueezePose
    let ui: UITweaks

    nonisolated var animatableData: AnimatablePair<Double, AnimatablePair<Double, Double>> {
        get { pose.animatable }
        set { pose.animatable = newValue }
    }

    func body(content: Content) -> some View {
        content
            .overlay(Color.black.opacity(pose.shade))
            .clipShape(RoundedRectangle(cornerRadius: ui.cardCornerRadius, style: .continuous))
            .shadow(color: .black.opacity(ui.cardShadowOpacity), radius: ui.cardShadowRadius * pose.shadowRadius, y: ui.cardShadowY * pose.shadowY)
    }
}

private struct DrawnPlace: ViewModifier, Animatable {
    var pose: SqueezePose
    let card: UUID
    let squeeze: StackSqueeze

    nonisolated var animatableData: AnimatablePair<Double, AnimatablePair<Double, Double>> {
        get { pose.animatable }
        set { pose.animatable = newValue }
    }

    func body(content: Content) -> some View {
        squeeze.drew(pose, on: card)
        return content.scaleEffect(pose.scale).offset(y: pose.drop)
    }
}

extension ThumbnailController {
    /// Return went down in the stack.
    func squeezeStack() {
        let shown = cardsInView, slots = model.slots
        guard let lowest = slots.firstIndex(where: { shown.contains($0.id) }) else { return }
        let numbers = slots.enumerated().map { ($1.id, max(0, $0 - lowest)) }
        model.squeeze.press(StackSqueeze.Column(numbers: Dictionary(numbers) { $1 }, inView: { [weak self] in self?.cardsAroundView ?? [] },
                                                viewPlace: { [model] in StackSqueeze.ViewPlace(scroll: model.scroll, widthScale: model.widthScale, slots: model.slots.count) },
                                                holdHover: { [weak self] in self?.holdHover(for: $0) }))
    }

    private var cardsAroundView: Set<UUID> {
        let shown = cardsInView, slots = model.slots
        let near = slots.indices.filter { index in
            (index - 2...index + 2).contains { slots.indices.contains($0) && shown.contains(slots[$0].id) }
        }
        return Set(near.map { slots[$0].id })
    }
}
