import SwiftUI

/// A deleted card's place in the column, held open while its picture peels off
/// (`docs/rules/peel.md`).
struct StackGap: Equatable {
    let card: Card
    /// The card as it was drawn when it was deleted, which it stays until its sheet covers it.
    let state: CardState
    /// The nearest card above and below, which say where the gap goes as cards come and go.
    fileprivate(set) var older: UUID?
    fileprivate(set) var newer: UUID?
    /// The sheet shows the card now, so the slot draws nothing.
    var covered = false

    init(_ card: Card, state: CardState, covered: Bool) {
        self.card = card
        self.state = state
        self.covered = covered
    }
}

/// One place in the drawn column: a card, or the gap a deleted one left.
struct StackSlot {
    let card: Card
    /// Where the card is in `StackModel.cards`; nil for a gap.
    let index: Int?
    /// Where the gap is in `StackModel.gaps`; nil for a card.
    let gap: Int?
    var id: UUID { card.id }
}

/// How much of each lift is still to go. A change that moves the cards to new slots lifts them back to
/// where they were by a part of its own, which springs from 1 to 0 (`StackModel.addLifts`). A card is
/// drawn at the sum of its parts, so a change that comes while another still runs leaves that one to
/// run out, and no card jumps or loses its speed.
struct LiftParts: VectorArithmetic {
    /// More changes than this within one spring take over the oldest part.
    static let count = 4
    var left = SIMD4<Double>(repeating: 0)

    static let zero = LiftParts()
    /// SwiftUI ends a spring once this is small, and draws the rest of the way in one frame. A whole
    /// lift can be hundreds of points, so it counts as a thousand here and what is left is too small to see.
    var magnitudeSquared: Double { (left * left).sum() * 1_000_000 }
    mutating func scale(by factor: Double) { left *= factor }
    static func + (a: LiftParts, b: LiftParts) -> LiftParts { LiftParts(left: a.left + b.left) }
    static func - (a: LiftParts, b: LiftParts) -> LiftParts { LiftParts(left: a.left - b.left) }

    /// How far below its slot a card with `lift` is drawn.
    func drawn(_ lift: SIMD4<Double>) -> CGFloat { CGFloat((lift * left).sum()) }

    /// How fast that changes, in points a second, on a spring that settles over `duration`. A
    /// critically damped spring that started at rest has (1 + u)e^-u of its way left at u = omega t.
    func speed(_ lift: SIMD4<Double>, over duration: Double) -> CGFloat {
        guard duration > 0 else { return 0 }
        let omega = Tween.omega(swiftUI: duration)
        return CGFloat((0..<Self.count).reduce(0.0) { sum, part in
            guard left[part] > 1e-6, left[part] < 1 else { return sum }
            let passed = Self.passed(left[part])
            return sum - lift[part] * omega * passed * exp(-passed)
        })
    }

    /// The u at which (1 + u)e^-u is `left`.
    private static func passed(_ left: Double) -> Double {
        let goal = log(left)
        var u = (-2 * goal).squareRoot() - goal
        for _ in 0..<8 {
            let step = (log1p(u) - u - goal) * (1 + u) / u
            u = max(u + step, 1e-9)
            if abs(step) < 1e-9 { break }
        }
        return u
    }
}

extension StackModel {
    /// The drawn column, newest first: the cards with the gaps among them.
    static func weave(_ cards: [Card], _ gaps: [StackGap]) -> [StackSlot] {
        guard !gaps.isEmpty else { return cards.enumerated().map { StackSlot(card: $1, index: $0, gap: nil) } }
        let place = Dictionary(uniqueKeysWithValues: cards.enumerated().map { ($1.id, $0) })
        var below: [Int: [Int]] = [:]
        for (index, gap) in gaps.enumerated() {
            let at = gap.older.flatMap { place[$0] } ?? gap.newer.flatMap { place[$0] }.map { $0 + 1 } ?? cards.count
            below[at, default: []].append(index)
        }
        return (0...cards.count).flatMap { index in
            (below[index] ?? []).map { StackSlot(card: gaps[$0].card, index: nil, gap: $0) }
                + (index < cards.count ? [StackSlot(card: cards[index], index: index, gap: nil)] : [])
        }
    }

    /// `gaps` in the order of `column`, the ids of the drawn column newest first, each held by the nearest of `cards`.
    static func anchored(_ gaps: [StackGap], in column: [UUID], among cards: Set<UUID>) -> [StackGap] {
        var held = Dictionary(uniqueKeysWithValues: gaps.map { ($0.card.id, $0) }), newer: UUID?
        var ordered: [StackGap] = []
        for id in column {
            if cards.contains(id) {
                for index in ordered.indices where ordered[index].older == nil { ordered[index].older = id }
                newer = id
            } else if var gap = held.removeValue(forKey: id) {
                gap.older = nil
                gap.newer = newer
                ordered.append(gap)
            }
        }
        return ordered
    }

    /// Takes deleted cards out of the column and holds their places open. `covered` are the ones whose
    /// slot shows nothing already. The others keep their marks until their sheet covers them.
    func holdGaps(for ids: Set<UUID>, covered: Set<UUID>) {
        let column = slots.map(\.id)
        let made = cards.filter { ids.contains($0.id) }.map { StackGap($0, state: CardState(of: $0, in: self), covered: covered.contains($0.id)) }
        if let hoveredCard, ids.contains(hoveredCard) { self.hoveredCard = nil }
        if let pressedCard, ids.contains(pressedCard) { self.pressedCard = nil }
        removeCards(keepsMarks: true) { ids.contains($0.id) }
        gaps = Self.anchored(gaps + made, in: column, among: Set(cards.map(\.id)))
        for gap in made where gap.covered { gap.card.marks?.clear() }
    }

    /// The sheets of `ids` are on screen over their cards, which stop drawing.
    func coverGaps(_ ids: Set<UUID>) {
        guard gaps.contains(where: { ids.contains($0.card.id) && !$0.covered }) else { return }
        gaps = gaps.map { gap in
            guard ids.contains(gap.card.id), !gap.covered else { return gap }
            var gap = gap
            gap.covered = true
            gap.card.marks?.clear()
            return gap
        }
    }

    /// Puts `next` in the column, where a card with a gap's id takes that gap's place.
    func fillGaps(with next: [Card]) {
        let column = slots.map(\.id), ids = Set(next.map(\.id))
        cards = next
        gaps = Self.anchored(gaps.filter { !ids.contains($0.card.id) }, in: column, among: ids)
    }

    /// Lets every gap go, with no motion of its own.
    func dropGaps() {
        if !faded.isEmpty { faded = [] }
        guard !gaps.isEmpty else { return }
        for gap in gaps { gap.card.marks?.clear() }
        gaps = []
    }

    /// Where the selected cards sit in the drawn column. A deleted card is still among them for a frame.
    func selectedSlots() -> [Int] { slots.indices.filter { isSelected(slots[$0].id) } }

    /// The selected cards as the column draws them, in the order they were selected.
    func drawnSelection() -> [Card] { selection.compactMap { id in slots.first { $0.id == id }?.card } }
}