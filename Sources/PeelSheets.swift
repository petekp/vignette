import CoreGraphics
import Foundation
import simd

/// The pictures of deleted cards that are peeling off, in the air or being pressed back down, and
/// what each frame does to them. It draws nothing and reads no clock: `PeelStage` and `PeelPlayer`
/// give it the time a frame will be on screen.
struct PeelSheets {
    /// Points from the top left of the stack's screen, y down.
    typealias Place = SIMD2<Double>

    /// A card's place in the column: its centre, and how wide the card is there.
    struct Slot {
        let place: Place
        let width: Double
    }

    struct Sheet {
        enum Phase: Equatable {
            /// Flat over its card, which is still drawn under it. It leaves at its `start`.
            case covering
            case moving
            /// Flat on its slot, which draws its card again with the next frame.
            case landing
            /// Flat over its card, which draws itself again.
            case landed(frames: Int)
        }

        var card: UUID
        let key: ScreenshotKey
        fileprivate(set) var phase: Phase
        fileprivate(set) var run: PeelRun
        fileprivate(set) var place: PeelPlace
        /// How wide its slot is, as a part of the width it was made at, on both axes.
        fileprivate(set) var width = PeelPlace(SIMD2(repeating: 1))
        /// How large and how dark the card was drawn when its sheet took over.
        fileprivate let scale: Double
        fileprivate let dim: Double
        fileprivate var start: TimeInterval
        /// Where the first slot's centre was, across the screen.
        fileprivate let origin: Double

        /// On its way back to a slot that does not draw its card yet.
        var isReturning: Bool { phase == .landing || (phase == .moving && !run.isLeaving) }

        /// Its card's place in the column stays empty for it.
        fileprivate func holdsSlot(at now: TimeInterval) -> Bool { phase == .covering || (phase == .moving && run.holdsSlot(at: now)) }

        fileprivate func isMoving(at now: TimeInterval) -> Bool {
            (phase == .moving && !run.hasEnded(at: now)) || place.isMoving(at: now) || width.isMoving(at: now)
        }
    }

    struct Look {
        let shape: SheetShape
        let place: Place
        let scale: Double
        let dim: Double
        let castsShadow: Bool
        let touching: Bool
        let loose: Double
    }

    struct Events: Equatable {
        /// Cards whose sheet lies flat on their slot again.
        var landed: [UUID] = []
        var gone: [ScreenshotKey] = []
        /// The last sheet that held a slot has let go of it.
        var letGo = false
    }

    /// How long the card's scale and dim take to leave the sheet.
    static let scaleSeconds = 0.25
    static let dimSeconds = 0.18
    /// How far apart the sheets of one delete start, and the most the last one waits.
    static let step = 0.03
    static let mostWait = 0.12
    /// How long Undo's first sheet waits for the column to make room.
    static let returnWait = 0.05
    /// How many frames a sheet stays over the card that took its place back, until that card is on screen.
    static let landedFrames = 3

    private(set) var sheets: [Sheet] = []

    var isEmpty: Bool { sheets.isEmpty }
    /// The sheet deleted first lies over the later ones, and in one delete the newest card's over the others.
    var fromLowest: [Sheet] { sheets.reversed() }
    var isCovering: Bool { sheets.contains { $0.phase == .covering } }

    func holdsSlot(at now: TimeInterval) -> Bool { sheets.contains { $0.holdsSlot(at: now) } }

    /// A frame after `now` looks different.
    func isMoving(at now: TimeInterval) -> Bool { sheets.contains { $0.isMoving(at: now) } }

    /// The sheets a frame at `now` shows, from the lowest. One whose way ended before `step` heard of it is
    /// gone, or flat on its slot, already.
    func shown(at now: TimeInterval) -> [Sheet] { fromLowest.filter { !($0.phase == .moving && $0.run.isLeaving && $0.run.hasEnded(at: now)) } }

    func sheet(of key: ScreenshotKey) -> Sheet? { sheets.first { $0.key == key } }

    // MARK: Leaving

    /// A deleted card's sheet, flat over the card until `begin`.
    mutating func cover(_ card: UUID, _ key: ScreenshotKey, path: PeelPath, pace: PeelPace, place: PeelPlace, scale: Double, dim: Double) {
        sheets.removeAll { $0.key == key }
        sheets.append(Sheet(card: card, key: key, phase: .covering, run: PeelRun(peeling: path, at: .infinity, pace: pace), place: place,
                            scale: scale, dim: dim, start: .infinity, origin: place.target.x))
    }

    /// The covering sheets of `cards` are on screen: they may leave, the first of them now and the others in turn.
    mutating func begin(_ cards: Set<UUID>, at now: TimeInterval, seconds scale: Double = 1) {
        let covering = sheets.indices.filter { cards.contains(sheets[$0].card) && sheets[$0].phase == .covering && sheets[$0].start == .infinity }
        let step = min(Self.step, Self.mostWait / Double(max(1, covering.count - 1))) * scale
        for (rank, index) in covering.enumerated() {
            let start = now + Double(rank) * step
            sheets[index].start = start
            sheets[index].run = PeelRun(peeling: sheets[index].run.path, at: start, pace: sheets[index].run.pace)
        }
    }

    /// The covering sheets whose turn has come start to move. Answers their cards.
    mutating func leave(at now: TimeInterval) -> Set<UUID> {
        let due = sheets.indices.filter { sheets[$0].phase == .covering && sheets[$0].start <= now }
        for index in due { sheets[index].phase = .moving }
        return Set(due.map { sheets[$0].card })
    }

    /// Deleted again while its sheet was on its way back: the sheet leaves from where it is. False
    /// when the card has no such sheet.
    mutating func leaveAgain(_ card: UUID, at now: TimeInterval) -> Bool {
        guard let index = sheets.firstIndex(where: { $0.card == card && $0.isReturning }) else { return false }
        sheets[index].phase = .moving
        sheets[index].run.leaveAgain(at: now, x: sheets[index].place.target.x - sheets[index].origin)
        return true
    }

    // MARK: Coming back

    enum Return { case turned, uncovered, none }

    /// Undo while the card's sheet is on its way out: the sheet turns round for the card's slot,
    /// under the id `card` has now. A sheet that has not moved yet is dropped, since the card is still drawn under it.
    mutating func comeBack(_ key: ScreenshotKey, as card: UUID, at now: TimeInterval) -> Return {
        guard let index = sheets.firstIndex(where: { $0.key == key }) else { return .none }
        switch sheets[index].phase {
        case .covering:
            sheets.remove(at: index)
            return .uncovered
        case .landing, .landed: return .none
        case .moving:
            guard sheets[index].run.isLeaving else { return .none }
            sheets[index].card = card
            sheets[index].run.comeBack(at: now)
            return .turned
        }
    }

    /// Undo once the sheet has gone: it comes in from past the screen's edge, `rank` places after the first.
    mutating func comeIn(_ card: UUID, _ key: ScreenshotKey, path: PeelPath, pace: PeelPace, place: PeelPlace, rank: Int, at now: TimeInterval,
                         seconds scale: Double = 1) {
        sheets.removeAll { $0.key == key }
        let start = now + (Self.returnWait + Double(rank) * Self.step) * scale
        sheets.append(Sheet(card: card, key: key, phase: .moving, run: PeelRun(returning: path, at: start, pace: pace), place: place,
                            scale: 1, dim: 0, start: start, origin: place.target.x))
    }

    // MARK: Following the column

    /// The slots moved: each sheet whose card still has one follows it over `duration`, on the
    /// column's spring. A sheet whose slot has closed keeps its own way.
    mutating func follow(_ slots: [UUID: Slot], over duration: Double, at now: TimeInterval) {
        for index in sheets.indices {
            guard let slot = slots[sheets[index].card] else { continue }
            sheets[index].place.move(to: slot.place, over: duration, at: now)
            sheets[index].width.move(to: SIMD2(repeating: slot.width / sheets[index].run.path.size.width), over: duration, at: now)
        }
    }

    /// The column was scrolled by hand. A sheet whose card still has a slot goes with it.
    mutating func scroll(by step: Place, _ slots: Set<UUID>) {
        for index in sheets.indices where slots.contains(sheets[index].card) { sheets[index].place.shift(by: step) }
    }

    /// Shift moved the cards of these slots: the sheets over them go down with them, on top of their own motion.
    mutating func push(_ steps: [UUID: Double]) {
        for index in sheets.indices {
            if let step = steps[sheets[index].card] { sheets[index].place.shift(by: SIMD2(0, step)) }
        }
    }

    // MARK: Time

    /// Moves on to the frame that will be on screen at `now`.
    mutating func step(to now: TimeInterval, from before: TimeInterval) -> Events {
        var events = Events()
        let held = holdsSlot(at: before)
        for index in sheets.indices.reversed() {
            switch sheets[index].phase {
            case .covering, .landing: continue
            case .landed(let frames) where frames > 1: sheets[index].phase = .landed(frames: frames - 1)
            case .landed: remove(index, &events)
            case .moving where sheets[index].run.hasEnded(at: now):
                if sheets[index].run.isLeaving {
                    remove(index, &events)
                } else {
                    sheets[index].phase = .landing
                    events.landed.append(sheets[index].card)
                }
            case .moving: continue
            }
        }
        events.letGo = held && !holdsSlot(at: now)
        return events
    }

    /// The slot of `card` draws it again. False when its sheet is moving again since it landed.
    mutating func land(_ card: UUID) -> Bool {
        guard let index = sheets.firstIndex(where: { $0.card == card }) else { return true }
        guard sheets[index].phase != .moving else { return false }
        if sheets[index].phase == .landing { sheets[index].phase = .landed(frames: Self.landedFrames) }
        return true
    }

    private mutating func remove(_ index: Int, _ events: inout Events) { events.gone.append(sheets.remove(at: index).key) }

    /// Drops the sheet of a card on its way back. False when it has none.
    mutating func remove(returning card: UUID) -> Bool {
        let count = sheets.count
        sheets.removeAll { $0.card == card && $0.isReturning }
        return sheets.count < count
    }

    /// Drops every sheet, or with `keepsLoose` all but those already lifted on their way out.
    mutating func drop(at now: TimeInterval, keepsLoose: Bool) {
        sheets.removeAll { !(keepsLoose && $0.phase == .moving && $0.run.isLeaving && !$0.run.holdsSlot(at: now)) }
    }

    func look(of sheet: Sheet, at now: TimeInterval, seconds scale: Double = 1) -> Look {
        let place = sheet.place.at(now), width = sheet.width.at(now).x
        func left(_ value: Double, _ rest: Double, _ duration: Double) -> Double {
            guard value != rest, now > sheet.start else { return value }
            guard duration > 0 else { return rest }
            return Tween.spring(value: value, velocity: 0, target: rest, omega: Tween.omega(swiftUI: duration), dt: now - sheet.start).value
        }
        let hasLanded = sheet.phase == .moving && !sheet.run.isLeaving && sheet.run.hasEnded(at: now)
        guard sheet.phase == .moving, !hasLanded else {
            let flat = sheet.phase == .covering
            return Look(shape: sheet.run.path.shape(at: 0), place: place, scale: width * (flat ? sheet.scale : 1), dim: flat ? sheet.dim : 0,
                        castsShadow: false, touching: false, loose: 0)
        }
        return Look(shape: sheet.run.shape(at: now), place: place, scale: width * left(sheet.scale, 1, Self.scaleSeconds * scale),
                    dim: left(sheet.dim, 0, Self.dimSeconds * scale), castsShadow: true, touching: sheet.run.touchesCard(at: now),
                    loose: sheet.run.loose(at: now))
    }
}