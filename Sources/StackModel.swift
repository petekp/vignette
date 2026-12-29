import AppKit
import SwiftUI

extension Notification.Name {
    static let annotatingChanged = Notification.Name("\(Identity.bundleID).annotating.changed")
}

@MainActor
final class StackModel: ObservableObject {
    @Published var cards: [Card] = [] {
        didSet {
            measured = nil
            woven = nil
            cardsWithNotices = nil
        }
    }
    /// The places deleted cards still hold, newest first (`StackGap`).
    @Published var gaps: [StackGap] = [] {
        didSet {
            measured = nil
            woven = nil
        }
    }

    private var measured: (width: CGFloat, sizes: [NSSize])?
    private var woven: (slots: [StackSlot], column: [(index: Int, id: UUID)])?
    private var cardsWithNotices: Set<UUID>?

    func slotSizes(in layout: StackLayout) -> [NSSize] {
        if let measured, measured.width == layout.widthScale { return measured.sizes }
        let sizes = slots.map { layout.drawn($0.card.size) }
        measured = (layout.widthScale, sizes)
        return sizes
    }

    func cardSizes(in layout: StackLayout) -> [NSSize] {
        gaps.isEmpty ? slotSizes(in: layout) : cards.map { layout.drawn($0.size) }
    }

    private var weave: (slots: [StackSlot], column: [(index: Int, id: UUID)]) {
        if let woven { return woven }
        let slots = Self.weave(cards, gaps)
        let made = (slots, slots.indices.reversed().map { (index: $0, id: slots[$0].id) })
        woven = made
        return made
    }
    /// The drawn column, newest first: the cards, and the gaps deleted ones hold open.
    var slots: [StackSlot] { weave.slots }
    /// `slots` from the top of the column down.
    var columnSlots: [(index: Int, id: UUID)] { weave.column }
    /// The view each card on screen takes its presses in, which says where the card is drawn.
    let cardViews = NSMapTable<NSUUID, NSView>(keyOptions: .strongMemory, valueOptions: .weakMemory)
    /// Not published: a press on Shift changes no slot.
    let squeeze = StackSqueeze()
    /// Cards drawn as nothing on the way in or out, where a fade stands in for a sheet.
    @Published var faded: Set<UUID> = []
    /// Cards on their way back whose slots are still empty frames. They are built one a frame while their
    /// sheets come in.
    @Published var unbuilt: Set<UUID> = []
    /// A selection that is drawn piece by piece, one a frame; nil once all of it shows.
    @Published var selectionEntrance: SelectionEntrance?
    struct SelectionEntrance {
        /// The cards that show it.
        var cards: Set<UUID>
        /// How many of the strip's rows are built. They stay out of sight until the entrance ends.
        var rows = 0
    }

    @Published var offscreen: Set<UUID> = []   // cards parked past the right screen edge
    @Published var entering: UUID? = nil       // the one card joining a visible column, for the length of its entrance
    /// How far below its slot each part of a card's lift starts (`LiftParts`).
    @Published private(set) var lift: [UUID: SIMD4<Double>] = [:]
    /// What is left of each part, springing to nothing over `liftDuration`. Every card shares it, so a
    /// card the column builds in mid-spring is drawn where the spring is (`CardColumn`).
    @Published var liftLeft = LiftParts()
    private(set) var liftDuration = 0.0
    /// The `liftLeft` of the last frame the column drew, which says where a card is on its way.
    var drawnLiftLeft = LiftParts()
    /// The column drew a frame; true while cards are on their way to their slots in it.
    var columnDrawn: (_ moves: Bool) -> Void = { _ in }
    /// The lowest slot in view when the column was last drawn, which the first card to slide out is counted from.
    var lowestDrawn = 0
    private var liftPart = 0
    /// Where each card entering a column that already shows cards falls in the slide-in's stagger,
    /// so the first to enter goes at once rather than after the cards that stayed (`StackEntrance`).
    @Published var entranceRanks: [UUID: Int] = [:]
    var slidingOut = false                     // picks the exit stagger order and curve for `offscreen`
    @Published var outCards: Set<UUID> = []    // cards currently in the annotator; their slots stay empty
    @Published var forming: Set<UUID> = []     // cards in a stitch's flight or on a peel sheet; drawn as nothing
    @Published var hoveredCard: UUID? = nil {
        didSet {
            guard hoveredCard != oldValue else { return }
            onHover(hoveredCard)
            prepareDrag(of: hoveredCard)
        }
    }
    /// The column is moving: the cards passing under the pointer do not take the hover.
    /// `ThumbnailController` clears it once the column stops, and tests the pointer itself then.
    var holdsHover = false
    @Published var pressedCard: UUID? = nil { didSet { if pressedCard != oldValue, pressedCard != nil { prepareDrag(of: pressedCard) } } }
    /// The card whose drag image is out. It stays as the press left it until the drag ends, so the
    /// card and the drag image never change size against each other.
    @Published var draggedCard: UUID? = nil
    @Published var overControl = false         // the mouse is on a card's button or circle, where a click does not draw
    /// A card is in the annotator. Set in `ThumbnailController.handle`, which is the one place the session changes.
    @Published var annotating = false {
        didSet { if annotating != oldValue { NotificationCenter.default.post(name: .annotatingChanged, object: self) } }
    }
    @Published var notices = CardNotices() {
        didSet { cardsWithNotices = nil }
    }
    /// The pins of the comments sent as these cards, by the card's file, on the card or on their way to it.
    @Published var sentPins: [ScreenshotKey: SentPins] = [:]
    /// The cards an agent showed (`vignette://show`), until each leaves the column, opens or is shown again.
    @Published var shown: [UUID: Shown] = [:]
    /// The corner's other cards are dimmed while shown cards are up: for the dwell of the last `show`.
    @Published var dimsUnshown = false
    /// The session that showed the card opening in the annotator now, which Send starts on.
    var openedShown: (opening: Opening, session: AgentAddress)?
    /// The selected cards, in the order they were selected. Every action, Stitch included, takes
    /// them in this order, and a card's circle shows its place here.
    @Published private(set) var selection: [UUID] = []
    @Published var focused: UUID? = nil        // keyboard focus ring
    /// The recent stack, as against thumbnails in the corner. It stays through a slide-out, which
    /// the view draws as the column it was.
    @Published private(set) var isStack = false
    /// How far the column is pulled down to show older cards. Every change is reported to
    /// `scrolled`, true toward older cards, whatever moved it: a wheel, a key, a capture's spring
    /// back, a stitch, a drag-select's auto-scroll or the panel's clamp.
    @Published var scroll: CGFloat = 0 {
        didSet { if scroll != oldValue { scrolled(scroll > oldValue) } }
    }
    var scrolled: (_ towardOlder: Bool) -> Void = { _ in }
    /// The card a drag-select began on. Its selection circle carries the sweep's gesture, which
    /// ends if the card's view goes.
    var sweepCard: UUID?
    /// The cards a removal's relayout carries through the view, kept built while it runs
    /// (`ThumbnailController.removeCards(where:)`).
    var carried: Set<UUID> = []
    /// The cards the column builds wherever they are (`CardColumn`): one in the annotator or in a
    /// stitch, whose slot a flight lands in; one pressed, dragged out, hovered or carrying a
    /// drag-select, whose gesture or hover would end with its view; one showing a notice, whose
    /// overlay keeps its own state; the focused and entering card; and those a relayout carries.
    var keptBuilt: Set<UUID> {
        let shown = cardsWithNotices ?? Set(cards.compactMap { notices.notice(on: $0.shot.key) == nil ? nil : $0.id })
        cardsWithNotices = shown
        return outCards.union(forming).union(carried).union(shown)
            .union([pressedCard, draggedCard, hoveredCard, focused, entering, sweepCard].compactMap { $0 })
    }
    /// Draws each card `lifts` below its slot, on top of what is left of the lifts before, until
    /// `liftLeft` springs over `duration`.
    func addLifts(_ lifts: [UUID: CGFloat], over duration: Double) {
        guard !lifts.isEmpty else { return }
        liftPart = (liftPart + 1) % LiftParts.count
        lift = Dictionary(uniqueKeysWithValues: slots.map { slot in
            var parts = lift[slot.id] ?? SIMD4(repeating: 0)
            parts[liftPart] = Double(lifts[slot.id] ?? 0)
            return (slot.id, parts)
        })
        liftDuration = duration
        liftLeft.left[liftPart] = 1
        drawnLiftLeft.left[liftPart] = 1
    }
    /// How far below its slot `id` was drawn in the last frame, and how fast it moved down.
    func drawnLift(_ id: UUID) -> (distance: CGFloat, speed: CGFloat) {
        guard let lift = lift[id] else { return (0, 0) }
        return (drawnLiftLeft.drawn(lift), drawnLiftLeft.speed(lift, over: liftDuration))
    }
    /// How far a two-finger swipe moves the column toward the screen's edge (`StackSwipe`).
    @Published var swipe: CGFloat = 0
    /// The swipe carries the column off the screen, or back, as one piece; the cards' own slide-out is off.
    @Published var swipeExit = false
    @Published var viewport: CGFloat = 0       // visible height of the column, at the stack's full width
    /// The room the Dock keeps at the bottom of the panel when the column is over it. See `StackArea`.
    @Published var safeBottom: CGFloat = 0
    /// How wide the stack is drawn, 1 at rest. It narrows while the annotator's frame comes near
    /// it; the column keeps its right edge, so the cards stay in their corner. See `StackLayout`.
    @Published var widthScale: CGFloat = 1
    /// 1 while the corner shows lone thumbnails and 0 in the stack, springing between them. The thumbnails
    /// behind the first one are drawn smaller by it (`StackLayout.scaleBehind`).
    @Published var loneness: CGFloat = 1
    /// The lone thumbnails as they came, newest first, once one has moved behind the first
    /// (`ThumbnailController.moveBehindFront`). Left and Right in the editor keep to it.
    var arrivals: [UUID]?

    /// No other card is in the column. The card itself may be out of it, as one in the annotator is.
    func isAlone(_ id: UUID) -> Bool { cards.allSatisfy { $0.id == id } }

    /// The card Left or Right in the editor opens from the screenshot `key`: the next older or newer
    /// one in the column that the editor can open. Nil at either end, or when `key` has no card here.
    func neighbor(of key: ScreenshotKey, _ page: EditorCore.Page) -> Card? {
        let images = pages.filter { $0.shot.kind == .image }
        guard let index = images.firstIndex(where: { $0.shot.key == key }) else { return nil }
        let next = page == .older ? index + 1 : index - 1
        return images.indices.contains(next) ? images[next] : nil
    }

    private var pages: [Card] {
        guard !isStack, let arrivals else { return cards }
        return cards.filter { !arrivals.contains($0.id) } + arrivals.compactMap { id in cards.first { $0.id == id } }
    }

    func follow(_ presentation: CornerPresentation) {
        if presentation.mode != .hidden, isStack != presentation.isStack { isStack = presentation.isStack }
    }

    var inSelectionMode: Bool { !selection.isEmpty }
    /// Cards show the selection circle. A corner holding two or more cards offers it too, and
    /// selecting there makes the corner the stack (`CornerPresentation`'s `.selected`). Not while
    /// a corner card is in the annotator, when the corner cannot become the stack.
    var offersSelection: Bool { isStack || (cards.count > 1 && !annotating) }
    var onAction: (ShotAction, [Card]) -> Void = { _, _ in }
    var onSweep: (CGFloat) -> Void = { _ in }       // y from the column top, during a drag from a circle
    var onSweepEnd: () -> Void = {}
    var onClickImage: (Card) -> Void = { _ in }
    /// What the cards a drag out of the stack drop. Each card's file when there is none.
    var drags: DragItems?
    var onHover: (UUID?) -> Void = { _ in }
    /// The selection changed: the cards that joined it, in the order they were picked, and the
    /// cards that left it.
    var onSelectionChanged: (_ added: [UUID], _ removed: [UUID]) -> Void = { _, _ in }

    /// Takes cards out of the column for good and lets their marks go, with every text still being
    /// drawn for them. A lone thumbnail that leaves for the annotator comes back, and does not come here.
    /// The focused card is where keys act; when it leaves, the newest card takes the focus.
    /// With `keepsMarks` the marks stay, for a card still drawn in the gap it leaves.
    func removeCards(keepsMarks: Bool = false, where leaves: (Card) -> Bool) {
        for card in cards where leaves(card) {
            if !keepsMarks { card.marks?.clear() }
            dropEndedPins(on: card.shot.key)
            if shown.removeValue(forKey: card.id) != nil {
                _ = notices.post(.unshown, on: card.shot.key, seen: false, noticeHold: 0)
                Log.write("[show] ended \(card.shot.url.lastPathComponent) by=left")
            }
        }
        if shown.isEmpty { dimsUnshown = false }
        let column = gaps.isEmpty ? [] : slots.map(\.id)
        if !forming.isEmpty || !unbuilt.isEmpty {
            let left = Set(cards.filter(leaves).map(\.id))
            forming.subtract(left)
            unbuilt.subtract(left)
        }
        cards.removeAll(where: leaves)
        if !gaps.isEmpty { gaps = Self.anchored(gaps, in: column, among: Set(cards.map(\.id))) }
        if let focused, !cards.contains(where: { $0.id == focused }) { self.focused = cards.first?.id }
    }

    /// Pins whose light is out leave with their card.
    func dropEndedPins(on file: ScreenshotKey) {
        if sentPins[file]?.phase == .ended { sentPins[file] = nil }
    }

    /// Drops the oldest card when the column holds more than `limit`. True when it did. A card in
    /// the annotator or in a stitch is passed over: it is coming back to its slot. So is a card an
    /// agent showed, which the person has not looked at yet.
    func removeOverflow(over limit: Int) -> Bool {
        let away = outCards.union(forming).union(shown.keys)
        guard cards.count > limit, let oldest = cards.last(where: { !away.contains($0.id) }) else { return false }
        removeCards { $0.id == oldest.id }
        deselect([oldest.id])
        return true
    }

    /// The cards a drag that starts on `id` carries: the whole selection, in the order it was
    /// selected, when `id` is in it.
    func dragCards(from id: UUID) -> [Card] {
        isSelected(id) ? selectedCards() : cards.filter { $0.id == id }
    }

    /// The items the drag of `cards` carries, asked for as the drag begins.
    func dragItems(_ cards: [Card]) -> [NSPasteboardWriting] {
        drags?.items(for: cards) ?? cards.map { $0.shot.url as NSURL }
    }

    /// The drag that started on `id` began or ended. The press becomes the drag, so the card keeps
    /// its size. The card may not have heard that the pointer left it during the drag, so at the end
    /// it loses the hover unless the pointer is on it.
    func drag(_ id: UUID, _ phase: DragSourceView.Phase) {
        switch phase {
        case .began:
            draggedCard = id
            if pressedCard == id { pressedCard = nil }
        case .ended(let pointerOnCard):
            if draggedCard == id { draggedCard = nil }
            if !pointerOnCard, !holdsHover, hoveredCard == id { hoveredCard = nil }
        }
    }

    /// Renders ahead for the drag that would start on `id`: its own card first, then the selection it carries.
    private func prepareDrag(of id: UUID?) {
        let cards = id.map(dragCards(from:)) ?? []
        drags?.prepare(cards.filter { $0.id == id } + cards.filter { $0.id != id })
    }

    func selectedCards() -> [Card] { selection.compactMap { id in cards.first { $0.id == id } } }

    /// A selected card's place in `selectedCards()`, counting from 1.
    func selectionNumber(of id: UUID) -> Int? { selection.firstIndex(of: id).map { $0 + 1 } }

    func isSelected(_ id: UUID) -> Bool { selection.contains(id) }
    /// Puts the cards that are not selected yet at the end of the selection, in the order given.
    func select(_ ids: [UUID]) { setSelection(selection + ids) }
    func deselect(_ ids: [UUID]) { setSelection(selection.filter { !ids.contains($0) }) }
    /// A card selected again goes to the end: its number is where it was picked this time.
    func toggleSelection(of id: UUID) { isSelected(id) ? deselect([id]) : select([id]) }
    func clearSelection() { setSelection([]) }
    /// Replaces the selection, keeping the given order. A card named twice keeps its first place.
    func setSelection(_ ids: [UUID]) {
        var seen = Set<UUID>()
        let was = selection
        selection = ids.filter { seen.insert($0).inserted }
        let added = selection.filter { !was.contains($0) }, removed = was.filter { !selection.contains($0) }
        if !added.isEmpty || !removed.isEmpty { onSelectionChanged(added, removed) }
    }
}
