import AppKit
import SwiftUI

/// The thumbnails rest on the Shift keys: a press in any app drops them and closes the gaps between them, and they
/// spring back as the key comes up (`docs/rules/stack.md`). Each card watches this and not `StackModel`,
/// so a press never lays the column out.
@MainActor
final class StackSqueeze: ObservableObject {
    /// What a press asks of the column.
    struct Column {
        /// Each card's number, counted up from the lowest card in view.
        let numbers: () -> [UUID: Int]
        /// The cards in view and the next two past either end, since a press can drop those into view. None is in the annotator.
        let inView: () -> Set<UUID>
        /// The numbers and the cards in view change only with this.
        let viewPlace: () -> ViewPlace
        /// The card, back from the annotator, has been drawn in its slot, or is out of view.
        let isBack: (UUID) -> Bool
        let mayStayDown: () -> Bool
        let holdHover: (TimeInterval) -> Void
        let followPointer: () -> Void
        /// Sends the sheets of `coming` to where their cards will be drawn.
        let moveSheets: () -> Void
    }

    struct ViewPlace: Equatable {
        let scroll: CGFloat
        let widthScale: CGFloat
        let slots: [UUID]
        /// The cards in the annotator, or on their way there or back.
        let out: Set<UUID>
    }

    /// A Shift key going down, on the clock of an event's timestamp.
    struct Press {
        let time: TimeInterval
        let isWithCommand: Bool
    }

    /// A tap shorter than this still shows.
    private static let shortestPress: TimeInterval = 0.07
    /// How long after the key comes up the pointer's hover waits for the cards.
    private static let settle: TimeInterval = 0.6
    /// Each Shift key's code, and the bit of an event's modifiers that says that key is down.
    private static let shiftKeys: [CGKeyCode: Int32] = [56: NX_DEVICELSHIFTKEYMASK, 60: NX_DEVICERSHIFTKEYMASK]

    var pressed: (Press) -> Void = { _ in }
    /// Hears the Shift keys, in Vignette's windows and in other apps.
    var isListening = false {
        didSet {
            guard isListening != oldValue else { return }
            monitors.compactMap { $0 }.forEach(GlobalEvents.shared.remove)
            monitors = isListening ? listen() : []
        }
    }
    private var monitors: [Any?] = []
    @Published private(set) var isDown = false
    private var numbers: [UUID: Int] = [:]
    private var column: Column?
    /// The cards that are drawn pressed, and the view they were chosen for. Posing a card costs the press's first
    /// frame whether or not it is in sight, so the rest stay as they were until the view comes near them.
    private var posed: (cards: Set<UUID>, viewPlace: ViewPlace)?
    /// Any other card takes its new pose at once, out of sight, with no spring to run.
    private var springing: Set<UUID> = []
    /// How each card was drawn in the last frame, for a flight or a peel that starts there. No entry is at rest.
    private(set) var drawn: [UUID: SqueezePose] = [:]
    /// Cards on their way back on a peel sheet. Each is posed before it is drawn, so its sheet lands where it will be.
    var coming: Set<UUID> = [] {
        didSet { if isDown, coming != oldValue { objectWillChange.send() } }
    }
    var isShiftDown: () -> Bool = {
        [CGEventSourceStateID.combinedSessionState, .hidSystemState].contains { CGEventSource.flagsState($0).contains(.maskShift) }
    }
    private var pressedAt: TimeInterval = 0
    private var releasedAt: TimeInterval = 0
    private var pointer = NSPoint.zero
    private var watch: Timer?

    /// `event`, a change of the modifiers, is one of the Shift keys going down. An event a script posts can lack the
    /// bits that name the key.
    static func isShiftPress(_ event: NSEvent) -> Bool {
        guard let key = shiftKeys[event.keyCode], event.modifierFlags.contains(.shift) else { return false }
        let bits = Int32(truncatingIfNeeded: event.modifierFlags.rawValue), sides = bits & (NX_DEVICELSHIFTKEYMASK | NX_DEVICERSHIFTKEYMASK)
        return sides == 0 || sides & key != 0
    }

    private func listen() -> [Any?] {
        KeyMonitors.flagsChanged { [weak self] event in
            guard Self.isShiftPress(event) else { return }
            let press = Press(time: event.timestamp, isWithCommand: event.modifierFlags.contains(.command))
            // The double tap hears the same event, and the stack it opens or closes comes first.
            DispatchQueue.main.async { self?.pressed(press) }
        }
    }

    func press(_ column: Column) {
        guard !isDown else { return }
        pressedAt = CACurrentMediaTime()
        self.column = column
        posed = nil
        isDown = true
        column.holdHover(Self.settle)
        column.moveSheets()
        guard watch == nil else { return }
        pointer = NSEvent.mouseLocation
        // The key can come up in another window or app, so its state is read rather than its event awaited.
        let watch = Timer(timeInterval: 1.0 / 120, repeats: true) { [weak self] timer in
            MainActor.assumeIsolated {
                guard let self else { return timer.invalidate() }
                self.step()
            }
        }
        RunLoop.main.add(watch, forMode: .common)
        self.watch = watch
    }

    private func step() {
        guard let column else { return }
        let now = CACurrentMediaTime()
        if isDown {
            column.holdHover(Self.settle)
            followColumn()
            let hasShown = now - pressedAt >= Self.shortestPress
            if !column.mayStayDown() || (hasShown && !isShiftDown()) { release(at: now) }
        } else if now - releasedAt >= Self.settle {
            watch?.invalidate()
            watch = nil
            self.column = nil
            return
        }
        // The hover is held, so a pointer that moves is followed here.
        let place = NSEvent.mouseLocation
        guard place != pointer, NSEvent.pressedMouseButtons == 0 else { return }
        pointer = place
        column.followPointer()
    }

    private func release(at now: TimeInterval) {
        guard let column else { return }
        springing = column.inView()
        isDown = false
        posed = nil
        releasedAt = now
        column.moveSheets()
    }

    /// Chosen as the first card is drawn, not as the key goes down: opening a card narrows the stack in the same
    /// turn as the press, and brings others into view.
    private func posedCards() -> Set<UUID> {
        if let posed { return posed.cards }
        guard let column else { return [] }
        let cards = column.inView()
        posed = (cards, column.viewPlace())
        numbers = column.numbers()
        springing = cards
        return cards
    }

    /// Numbers the cards again as the column scrolls, narrows, and gains or loses cards, and poses those that come
    /// into view. A card that lands from the annotator is drawn at rest first, so it goes down on the spring.
    func followColumn() {
        guard isDown, let column, let posed else { return }
        springing = posed.cards
        let viewPlace = column.viewPlace()
        guard posed.viewPlace != viewPlace, posed.viewPlace.out.subtracting(viewPlace.out).allSatisfy(column.isBack) else { return }
        let cards = posed.cards.union(column.inView()).subtracting(viewPlace.out), numbers = column.numbers()
        self.posed = (cards, viewPlace)
        guard cards != posed.cards || numbers != self.numbers else { return }
        self.numbers = numbers
        objectWillChange.send()
    }

    /// Where a card on its way back will be drawn in `slot`.
    func landing(of card: UUID, in slot: NSRect, ui: UITweaks) -> NSRect {
        coming.contains(card) ? pose(of: card, inSlot: false, ui: ui).frame(in: slot) : slot
    }

    fileprivate func pose(of card: UUID, inSlot: Bool, ui: UITweaks) -> SqueezePose {
        let isComing = coming.contains(card)
        guard isDown, inSlot || isComing, posedCards().contains(card), let number = numbers[card] else { return SqueezePose() }
        // A sheet carries no shade, so its card darkens once it has landed.
        let depth = ui.shiftDepth, dark = isComing ? 0 : 0.1 * min(depth, 1)
        guard Settings.shared.motionScale > 0 else { return SqueezePose(dark: Settings.shared.fadeScale > 0 ? dark : 0) }
        return SqueezePose(drop: depth * SqueezeCurve.drop(number), press: depth, dark: dark)
    }

    fileprivate func spring(of card: UUID, ui: UITweaks) -> Animation? {
        guard springing.contains(card), let number = numbers[card] else { return nil }
        // Its sheet moves on this spring (`followSlots`).
        if coming.contains(card) { return Anim.spring(ui.relayoutDuration) }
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
    static func bounce(down: Bool, ui: UITweaks) -> Double { down ? 0.08 : 0.05 + 0.62 * ui.shiftBounce }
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
    /// Presses the thumbnails down as a Shift key goes down, whichever window or app has the keys. The press that opened
    /// the stack came before it took the keys.
    func shiftPressed(_ press: StackSqueeze.Press) {
        guard press.time > keyedAt, answersShift(withCommand: press.isWithCommand) else { return }
        let hadKeys = keys.isKeyed
        model.squeeze.press(StackSqueeze.Column(
            numbers: { [weak self] in self?.numbersFromLowest ?? [:] }, inView: { [weak self] in self?.cardsAroundView ?? [] },
            viewPlace: { [model] in
                StackSqueeze.ViewPlace(scroll: model.scroll, widthScale: model.widthScale, slots: model.slots.map(\.id), out: model.outCards)
            },
            isBack: { [weak self] in self?.isBackInSlot($0) ?? true },
            mayStayDown: { [weak self] in self?.answersShift(withCommand: !hadKeys && NSEvent.modifierFlags.contains(.command)) == true },
            holdHover: { [weak self] in self?.holdHover(for: $0, keepsFocus: true) },
            followPointer: { [weak self] in self?.hoverAtRest() },
            moveSheets: { [weak self] in
                guard let self else { return }
                followSlots(over: ui.relayoutDuration)
            }))
    }

    /// Shift with Command is a shortcut, and Command-Shift-3 takes a picture of the screen, so the thumbnails stay still
    /// for it unless the stack has the keys.
    private func answersShift(withCommand: Bool) -> Bool {
        thumbnailsAreOnScreen && (keys.isKeyed || !withCommand)
    }

    /// Until the last of them has slid out.
    private var thumbnailsAreOnScreen: Bool {
        guard visible else { return model.slidingOut }
        return !steppedAside || CACurrentMediaTime() < asideAt
    }

    private func isBackInSlot(_ card: UUID) -> Bool {
        !cardsAroundView.contains(card) || model.cardViews.object(forKey: card as NSUUID)?.window != nil
    }

    private var numbersFromLowest: [UUID: Int] {
        let shown = cardsInView, slots = model.slots
        guard let lowest = slots.firstIndex(where: { shown.contains($0.id) }) else { return [:] }
        return Dictionary(slots.enumerated().map { ($1.id, max(0, $0 - lowest)) }) { $1 }
    }

    private var cardsAroundView: Set<UUID> {
        let shown = cardsInView, slots = model.slots
        let near = slots.indices.filter { index in
            (index - 2...index + 2).contains { slots.indices.contains($0) && shown.contains(slots[$0].id) }
        }
        return Set(near.map { slots[$0].id }).subtracting(model.outCards)
    }
}
