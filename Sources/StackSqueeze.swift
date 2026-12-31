import AppKit
import SwiftUI

/// The thumbnails rest on the Shift keys: a press in any app pushes them down and closes the gaps between them, and they
/// come back as the key comes up (`docs/rules/stack.md`). `StackPush` holds the springs, and this steps them while anything
/// moves. Each card watches its own `CardPress`, so a press never lays the column out.
@MainActor
final class StackSqueeze: NSObject {
    /// What a press asks of the column.
    struct Column {
        /// The slots that can take a push, from the lowest up.
        let slots: () -> [Slot]
        /// `slots` changes only with this.
        let viewPlace: () -> ViewPlace
        let isInSight: () -> Bool
        let mayStayDown: () -> Bool
        /// The keys go to a text field or another app, so a key pressed may be a letter.
        let mayType: () -> Bool
        let holdHover: (TimeInterval) -> Void
        let followPointer: () -> Void
        /// Moves the sheets that lie over these cards' slots as far down as their cards moved.
        let pushSheets: ([UUID: Double]) -> Void
    }

    struct Slot {
        let id: UUID
        /// Counted up from the lowest card in view that can take a push.
        let number: Int
        /// In view, or one of the next two past either end, since a press can drop those into view.
        let isNearView: Bool
        /// On screen.
        let centre: NSPoint
    }

    struct ViewPlace: Equatable {
        let scroll: CGFloat
        let widthScale: CGFloat
        let slots: [UUID]
        /// The cards that take no push: in the annotator, or on their way there or back.
        let out: Set<UUID>
    }

    /// A Shift key going down, on the clock of an event's timestamp.
    struct Press {
        let time: TimeInterval
        let isRight: Bool
        let isWithCommand: Bool
    }

    /// A tap shorter than this still shows.
    private static let shortestPress: TimeInterval = 0.07
    /// How long after the key comes up the pointer's hover waits for the cards.
    private static let settle: TimeInterval = 0.6
    private static let leftShift: CGKeyCode = 56, rightShift: CGKeyCode = 60
    /// Each Shift key's code, and the bit of an event's modifiers that says that key is down.
    private static let shiftKeys: [CGKeyCode: Int32] = [leftShift: NX_DEVICELSHIFTKEYMASK, rightShift: NX_DEVICERSHIFTKEYMASK]

    var pressed: (Press) -> Void = { _ in }
    /// The screen the thumbnails are on.
    var screen: () -> NSScreen? = { NSScreen.main }
    /// Hears the Shift keys, in Vignette's windows and in other apps.
    var isListening = false {
        didSet {
            guard isListening != oldValue else { return }
            monitors.compactMap { $0 }.forEach(GlobalEvents.shared.remove)
            monitors = isListening ? listen() : []
            if !isListening { stop() }
        }
    }
    private var monitors: [Any?] = []
    private var push = StackPush()
    private var column: Column?
    private var viewPlace: ViewPlace?
    private var centres: [UUID: NSPoint] = [:]
    private let presses = NSMapTable<NSUUID, CardPress>(keyOptions: .strongMemory, valueOptions: .weakMemory)
    /// How each card is drawn now, for a flight or a peel that starts there. No entry is at rest.
    private(set) var drawn: [UUID: SqueezePose] = [:]
    /// Cards on their way back on a peel sheet. A sheet carries no shade, so its card darkens once it has landed.
    var coming: Set<UUID> = []
    var isShiftDown: () -> Bool = {
        [CGEventSourceStateID.combinedSessionState, .hidSystemState].contains { CGEventSource.flagsState($0).contains(.maskShift) }
    }
    private var pressedAt: TimeInterval = 0
    private var isRight = true
    private var keyPresses = KeyQuiet.presses
    private var pointer = NSPoint.zero
    private var link: ScreenLink?
    private lazy var refreshes = Refreshes { [weak self] in self?.step(to: $0) }
    private var steppedTo = CACurrentMediaTime()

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
            let press = Press(time: event.timestamp, isRight: event.keyCode == Self.rightShift, isWithCommand: event.modifierFlags.contains(.command))
            // The double tap hears the same event, and the stack it opens or closes comes first.
            DispatchQueue.main.async { self?.pressed(press) }
        }
    }

    /// What the card's view watches to know how it is drawn.
    func press(on card: UUID) -> CardPress {
        if let press = presses.object(forKey: card as NSUUID) { return press }
        let press = CardPress(drawn[card] ?? SqueezePose())
        presses.setObject(press, forKey: card as NSUUID)
        return press
    }

    private var tuning: StackPush.Tuning {
        let ui = Settings.shared.data.ui
        return StackPush.Tuning(depth: ui.shiftDepth, speed: ui.shiftSpeed, variation: ui.shiftVariation)
    }

    func press(_ press: Press, on column: Column) {
        guard Settings.shared.fadeScale > 0, tuning.depth > 0 else { return }
        let now = CACurrentMediaTime()
        self.column = column
        wake(at: now)
        // It came up since the last frame.
        if push.isDown, press.isRight == isRight { push.release(tuning) }
        follow()
        push.press(isRight: press.isRight, letters: column.mayType() ? lettersBefore : 0, tuning)
        keyPresses = KeyQuiet.presses
        pressedAt = now
        isRight = press.isRight
        column.holdHover(Self.settle)
        run()
    }

    /// Something landed on `card`. It adds to a press under way, and to the landings before it.
    func land(on card: UUID, _ knock: StackPush.Knock, in column: Column) {
        guard Settings.shared.motionScale > 0 else { return }
        // A press asks more of its column than a landing does.
        self.column = self.column ?? column
        wake(at: CACurrentMediaTime())
        follow()
        push.land(on: card, knock)
        column.holdHover(Self.settle)
        run()
    }

    /// Time went by with everything at rest, if it was.
    private func wake(at now: TimeInterval) {
        guard link == nil else { return }
        push.rest(for: now - steppedTo)
        steppedTo = now
        pointer = NSEvent.mouseLocation
        viewPlace = nil
    }

    private func run() {
        guard link == nil else { return }
        link = ScreenLink(refreshes, #selector(Refreshes.refreshed), name: "StackSqueeze", fullRate: true, thread: Refreshes.thread) { [weak self] in
            self?.screen()
        }
    }

    /// The keys pressed since the last press, up to 5, and fewer the longer ago the last of them was. macOS 27.3 can tell of
    /// them half a second late (`KeyQuiet`).
    private var lettersBefore: Double {
        Double(min(5, KeyQuiet.presses &- keyPresses)) * exp(-max(0, KeyQuiet.secondsSincePress) / 0.9)
    }

    /// Moves the cards on to where they are at `now`.
    func step(to now: TimeInterval) {
        guard let column, now > steppedTo else { return }
        guard column.isInSight() else { return stop() }
        if push.isDown {
            column.holdHover(Self.settle)
            // The key can come up in another window or app, so its state is read rather than its event awaited.
            let hasShown = now - pressedAt >= Self.shortestPress
            let pressesNow = KeyQuiet.presses
            if !column.mayStayDown() || (hasShown && !isShiftDown()) { push.release(tuning) }
            else if pressesNow != keyPresses, column.mayType() { push.letter() }
            keyPresses = pressesNow
        }
        follow()
        // The hover is held, so a pointer that moves is followed here.
        let place = NSEvent.mouseLocation, hasMoved = place != pointer
        pointer = place
        let settings = Settings.shared, moves = settings.motionScale > 0, scale = moves ? settings.motionScale : settings.fadeScale
        guard scale > 0 else { return stop() }
        push.advance(by: (now - steppedTo) / scale, tuning, moves: moves, nearPointer: { nearPointer($0) }, unshaded: coming)
        steppedTo = now
        draw(push.poses)
        if hasMoved, NSEvent.pressedMouseButtons == 0 { column.followPointer() }
        if push.isAtRest { stop() }
    }

    /// Numbers the cards again as the column scrolls, narrows, and gains or loses cards.
    private func follow() {
        guard let column else { return }
        let now = column.viewPlace(), before = viewPlace
        guard now != before else { return }
        viewPlace = now
        let slots = column.slots(), wereThere = before.map { Set($0.slots).subtracting($0.out) } ?? []
        centres = Dictionary(slots.map { ($0.id, $0.centre) }) { $1 }
        push.follow(slots.map {
            StackPush.Place(id: $0.id, number: $0.number, isNearView: $0.isNearView, wasThere: wereThere.contains($0.id), nearPointer: nearPointer($0.id))
        })
    }

    private func nearPointer(_ card: UUID) -> Double {
        guard let centre = centres[card] else { return 0 }
        return max(0, 1 - hypot((pointer.x - centre.x) * 0.7, pointer.y - centre.y) / 190)
    }

    private func draw(_ poses: [UUID: SqueezePose]) {
        let before = drawn
        drawn = poses
        var moved: [UUID: Double] = [:]
        for card in Set(before.keys).union(poses.keys) {
            let old = before[card] ?? SqueezePose(), new = poses[card] ?? SqueezePose()
            guard old != new else { continue }
            // A card whose gap has closed has no pose. Its sheet is in the air, and keeps its own way.
            if poses[card] != nil, old.drop != new.drop { moved[card] = new.drop - old.drop }
            presses.object(forKey: card as NSUUID)?.pose = new
        }
        if !moved.isEmpty { column?.pushSheets(moved) }
    }

    private func stop() {
        link?.invalidate()
        link = nil
        push.stop()
        draw([:])
        column = nil
        viewPlace = nil
    }
}

/// Passes a display link's refreshes to the main thread, the newest when several wait. The link calls on a thread of its
/// own, since macOS asks the window server for the display's state in each call, and that can take longer than a frame.
private final class Refreshes: NSObject, @unchecked Sendable {
    static let thread = LinkThread(name: "\(Identity.bundleID).stack.refreshes")
    private let lock = NSLock()
    private var waiting: TimeInterval?
    private let step: @MainActor (TimeInterval) -> Void

    init(step: @escaping @MainActor (TimeInterval) -> Void) { self.step = step }

    @objc func refreshed(_ link: CADisplayLink) {
        let time = link.targetTimestamp
        let isAsked = lock.withLock {
            defer { waiting = time }
            return waiting != nil
        }
        guard !isAsked else { return }
        DispatchQueue.main.async { [self] in
            let newest = lock.withLock {
                defer { waiting = nil }
                return waiting
            }
            if let newest { step(newest) }
        }
    }
}

/// How one card is drawn under a press. Its view watches this and nothing else of the press.
@MainActor
final class CardPress: ObservableObject {
    @Published fileprivate(set) var pose: SqueezePose
    /// The pose SwiftUI last laid the card out with, a turn behind `pose` as the springs step.
    fileprivate(set) var laidOut: SqueezePose

    init(_ pose: SqueezePose = SqueezePose()) { (self.pose, laidOut) = (pose, pose) }

    /// How far the point at `place`, from the card's middle with y down, is about to move.
    func ahead(at place: CGVector) -> CGVector {
        let now = pose.moved(place), was = laidOut.moved(place)
        return CGVector(dx: now.dx - was.dx, dy: now.dy - was.dy)
    }
}

/// How a card is drawn: its drop and how far to the right it is, in points, how hard it is pressed (1 at the depth it was tuned
/// at), which shrinks it and tightens its shadow, how dark it is, and how it leans, in degrees.
struct SqueezePose: Equatable {
    var drop = 0.0
    var aside = 0.0
    var press = 0.0
    var dark = 0.0
    var tilt = 0.0

    var scale: Double { 1 - 0.012 * press }
    private var tightness: Double { min(max(press, 0), 1) }
    var shadowRadius: Double { 1 - 0.6 * tightness }
    var shadowY: Double { 1 - 0.7 * tightness }
    var shade: Double { min(max(dark, 0), 1) }

    /// Where the point at `place` is drawn, both from the middle of the card at rest with y down.
    func moved(_ place: CGVector) -> CGVector {
        let turn = tilt * .pi / 180
        return CGVector(dx: scale * (place.dx * cos(turn) - place.dy * sin(turn)) + aside, dy: scale * (place.dx * sin(turn) + place.dy * cos(turn)) + drop)
    }

    /// `slot` as a card in it is drawn, in screen coordinates, but for its lean.
    func frame(in slot: NSRect) -> NSRect {
        slot.insetBy(dx: slot.width * (1 - scale) / 2, dy: slot.height * (1 - scale) / 2).offsetBy(dx: aside, dy: -drop)
    }
}

extension View {
    /// The card's picture, clipped, with the shadow it casts and the shade a press puts on it.
    func squeezedPicture(_ press: CardPress, ui: UITweaks) -> some View { modifier(SqueezedPicture(press: press, ui: ui)) }

    /// The whole card, moved, shrunk and leaning.
    func squeezedPlace(_ press: CardPress) -> some View { modifier(SqueezedPlace(press: press)) }
}

private struct SqueezedPicture: ViewModifier {
    @ObservedObject var press: CardPress
    let ui: UITweaks

    func body(content: Content) -> some View {
        let pose = press.pose
        // The springs are stepped, so an animation the column runs in the same turn must not ease them again.
        content.transaction { $0.animation = nil } body: {
            $0.overlay(Color.black.opacity(pose.shade))
                .clipShape(RoundedRectangle(cornerRadius: ui.cardCornerRadius, style: .continuous))
                .shadow(color: .black.opacity(ui.cardShadowOpacity), radius: ui.cardShadowRadius * pose.shadowRadius, y: ui.cardShadowY * pose.shadowY)
        }
    }
}

private struct SqueezedPlace: ViewModifier {
    @ObservedObject var press: CardPress

    func body(content: Content) -> some View {
        let pose = press.pose
        press.laidOut = pose
        return content.transaction { $0.animation = nil } body: {
            $0.scaleEffect(pose.scale).rotationEffect(.degrees(pose.tilt)).offset(x: pose.aside, y: pose.drop)
        }
    }
}

extension ThumbnailController {
    /// Pushes the thumbnails down as a Shift key goes down, whichever window or app has the keys. The press that opened
    /// the stack came before it took the keys.
    func shiftPressed(_ press: StackSqueeze.Press) {
        guard press.time > keyedAt, answersShift(withCommand: press.isWithCommand) else { return }
        let hadKeys = keys.isKeyed
        model.squeeze.press(press, on: pushedColumn { [weak self] in
            self?.answersShift(withCommand: !hadKeys && NSEvent.modifierFlags.contains(.command)) == true
        })
    }

    func landed(on card: UUID, _ knock: StackPush.Knock) { model.squeeze.land(on: card, knock, in: pushedColumn { false }) }

    private func pushedColumn(mayStayDown: @escaping () -> Bool) -> StackSqueeze.Column {
        StackSqueeze.Column(
            slots: { [weak self] in self?.slotsToPush ?? [] },
            viewPlace: { [model, flights] in
                StackSqueeze.ViewPlace(scroll: model.scroll, widthScale: model.widthScale, slots: model.slots.map(\.id),
                                       out: model.outCards.subtracting(flights.pushed))
            },
            isInSight: { [weak self] in self?.thumbnailsAreInSight == true },
            mayStayDown: mayStayDown,
            mayType: { [weak self] in self?.keys.isKeyed == false },
            holdHover: { [weak self] in self?.holdHover(for: $0, keepsFocus: true) },
            followPointer: { [weak self] in self?.hoverAtRest() },
            pushSheets: { [weak self] in self?.peels.push($0) })
    }

    /// Shift with Command is a shortcut, and Command-Shift-3 takes a picture of the screen, so the thumbnails stay still
    /// for it unless the stack has the keys.
    private func answersShift(withCommand: Bool) -> Bool {
        thumbnailsAreInSight && (keys.isKeyed || !withCommand)
    }

    /// Until the last of them has slid out, with the picture that leaves the annotator with them and the sheets in the air.
    private var thumbnailsAreInSight: Bool {
        guard !visible || steppedAside else { return true }
        guard visible || model.slidingOut else { return false }
        return CACurrentMediaTime() < outOfSightAt || leavingWithColumn != nil || !flights.pushed.isEmpty || peels.isBusy
    }

    private var slotsToPush: [StackSqueeze.Slot] {
        let slots = model.slots, sizes = slotSizes, shown = cardsInView, out = model.outCards.subtracting(flights.pushed)
        guard let lowest = slots.firstIndex(where: { shown.contains($0.id) && !out.contains($0.id) }) else { return [] }
        let highest = slots.lastIndex { shown.contains($0.id) } ?? lowest, near = lowest - 2...highest + 2
        let panelFrame = panel.frame, layout = layout, safeBottom = area.safeBottom
        return zip(slots.indices, layout.cardSpans(sizes)).compactMap { index, span in
            guard !out.contains(slots[index].id) else { return nil }
            let frame = layout.cardFrame(sizes[index], bottom: span.bottom, panelFrame: panelFrame, scroll: model.scroll, safeBottom: safeBottom)
            return StackSqueeze.Slot(id: slots[index].id, number: max(0, index - lowest), isNearView: near.contains(index),
                                     centre: NSPoint(x: frame.midX, y: frame.midY))
        }
    }
}
