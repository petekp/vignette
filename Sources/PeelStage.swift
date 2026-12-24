import AppKit
import QuartzCore
import simd

/// A card whose picture is about to move, as the stack has it. Places are from the top left of the
/// stack's screen, y down.
struct PeelCard {
    let card: Card
    /// The card's size at the stack's width.
    let size: CGSize
    /// The centre of its slot.
    let slot: SIMD2<Double>
    /// Where the card is drawn now, and how fast it moves there.
    var centre: SIMD2<Double>
    var speed = SIMD2<Double>(repeating: 0)
    var scale = 1.0
    var dim = 0.0
    /// How the card was drawn, for the controls it wears; nil when they are not drawn.
    var state: CardState?
    var onTrash = false

    func moved(by step: SIMD2<Double>) -> PeelCard {
        guard step != .zero else { return self }
        var card = PeelCard(card: card, size: size, slot: slot + step, centre: centre + step)
        (card.speed, card.scale, card.dim, card.state, card.onTrash) = (speed, scale, dim, state, onTrash)
        return card
    }
}

/// Runs the pictures of deleted cards: makes them, draws a frame of them at each refresh while one is
/// in the air, and says when the stack may move on (`docs/rules/peel.md`).
@MainActor
final class PeelStage: NSObject {
    /// The sheets of these cards are on screen over them, so the stack stops drawing the cards.
    var covered: (Set<UUID>) -> Void = { _ in }
    /// No sheet holds its slot any more.
    var letGo: () -> Void = {}
    /// This card's sheet lies flat on its slot, so the stack draws the card.
    var landed: (UUID) -> Void = { _ in }
    /// Nothing is in the air.
    var emptied: () -> Void = {}
    /// Where the column fades out at its ends: the top fade's start and end and the bottom one's.
    var fade: () -> SIMD4<Double> = { SIMD4(-2, -1, 1e6, 1e6 + 1) }

    /// How many refreshes the covering sheets are given to reach the screen, once drawn, when the
    /// display does not say, and how many to be drawn at all.
    private static let coverTicks = 3
    private static let mostCoverTicks = 30
    private static let wornAtOnce = 2
    /// How long after the last sheet its drawing memory goes.
    private static let restSeconds = 0.5
    private static let reportSeconds = 0.1

    /// What the stack does as a frame reaches the screen.
    private typealias Change = (_ drawn: Bool) -> Void

    private(set) var sheets = PeelSheets()
    private let materials = PeelMaterials()
    private var surface: PeelSurface?
    private var link: ScreenLink?
    private var display: NSNumber?
    private var screen: NSScreen? { display.flatMap { shown in NSScreen.screens.first { $0.displayNumber == shown } } }
    private var ui = UITweaks()
    private var launches = 0
    /// Changes of the stack that wait for the next frame, to reach the screen with it.
    private var changes: [Change] = []
    private var waiting: [() -> Void] = []
    /// The covering sheets not yet known to be on screen, one for each delete.
    private var covers: [Cover] = []
    private var coversMade = 0
    private struct Cover {
        let run: Int
        var cards: Set<UUID>
        var isDrawn = false
        var isShown = false
        /// Refreshes since the sheets were asked for, and since they were first drawn.
        var ticks = (asked: 0, drawn: 0)

        var mayLeave: Bool { isShown || ticks.drawn >= PeelStage.coverTicks || ticks.asked >= PeelStage.mostCoverTicks }
    }
    /// How far the column has been scrolled by hand.
    private var scrolled = 0.0
    private var last: TimeInterval = 0
    private var period: CFTimeInterval = 1.0 / 60
    private var rest: DispatchWorkItem?
    private var surround: PeelSurround { PeelSurround(ui) }
    /// The moment the frame on screen was drawn for, which a change of course starts from.
    private var now: TimeInterval { link?.isPaused == false && last > 0 ? last : CACurrentMediaTime() }
    private var pace: Double { Settings.shared.motionScale }

    /// A sheet is on screen or being made.
    var isBusy: Bool { !sheets.isEmpty || materials.isMaking }
    /// The cards whose sheets are on their way back to a slot.
    var returning: Set<UUID> {
        materials.returning.union(sheets.sheets.filter { $0.phase == .moving && !$0.run.isLeaving }.map(\.card))
    }
    /// A sheet holds its slot, or one that will is being made.
    var holdsSlots: Bool { sheets.holdsSlot(at: now) || materials.isMakingLeaving }

    /// Refreshes are followed: a sheet is on screen or being made, or something waits for the next one.
    var isRunning: Bool { isBusy || !waiting.isEmpty }

    /// Runs `body` when a coming refresh is prepared, each refresh taking one, so that its work and
    /// what this one already holds do not make one frame late together.
    func nextFrame(_ body: @escaping () -> Void) {
        guard link != nil else { return DispatchQueue.main.async(execute: body) }
        waiting.append(body)
        start()
    }

    // MARK: Ready

    /// Makes what the first delete needs, and puts the window over `stack`.
    func ready(over stack: NSWindow, on screen: NSScreen) {
        guard let renderer = PeelRenderer.shared else { return }
        rest?.cancel()
        if display != screen.displayNumber {
            link?.invalidate()
            link = nil
        }
        display = screen.displayNumber
        let surface = surface ?? PeelSurface()
        self.surface = surface
        surface.orderIn(over: stack, on: screen)
        renderer.frames.async { renderer.prepare(sheets: 1) }
        if link == nil {
            let link = ScreenLink(self, #selector(tick), fullRate: true) { [weak self] in self?.screen ?? NSScreen.main }
            link.isPaused = true
            self.link = link
            if isRunning { start() }
        }
    }

    /// The stack has gone. The window follows once nothing is in the air.
    func stackGone() {
        guard !isRunning else { return }
        surface?.orderOut()
        link?.invalidate()
        link = nil
    }

    // MARK: Leaving

    /// Peels the pictures of deleted cards off the stack, the newest first.
    func peel(_ cards: [PeelCard], ui: UITweaks) {
        self.ui = ui
        surface?.frames.ask()
        let paces = PeelPace(ui)
        make(cards, returns: false, ui: ui, chance: { [self] _ in
            launches += 1
            return PeelPath.chance(launches)
        }) { [weak self] made in
            guard let self else { return }
            for (card, path) in made {
                var place = PeelPlace(card.centre, speed: card.speed)
                place.move(to: card.slot, over: ui.peelCloseDuration, at: now)
                sheets.cover(card.card.id, card.card.shot.key, path: path, pace: paces, place: place, scale: card.scale, dim: card.dim)
            }
            layOver(made.map(\.0))
        }
        wear(cards)
    }

    /// The sheet of a card on its way back turns round again. False when it has none in the air.
    func leaveAgain(_ card: UUID) -> Bool {
        if materials.cancel(returning: card) { return true }
        guard sheets.leaveAgain(card, at: now) else { return false }
        reach()
        return true
    }

    /// Takes the sheet of a card on its way back off the screen. False when it has none.
    func giveUp(_ card: UUID) -> Bool {
        if materials.cancel(returning: card) { return true }
        return sheets.remove(returning: card)
    }

    /// Builds the controls the leaving `cards` wear, a few in each frame while their sheets are made.
    private func wear(_ cards: [PeelCard]) {
        for first in stride(from: 0, to: cards.count, by: Self.wornAtOnce) {
            nextFrame { [weak self] in
                guard let self else { return }
                let still = cards[first...].prefix(Self.wornAtOnce).filter { self.materials.isMaking($0.card.shot.key, for: $0.card.id) }
                surface?.chrome.prepare(still.compactMap(PeelChrome.Worn.init))
            }
        }
    }

    /// The sheets are drawn flat over their cards, with the controls the cards wore over them.
    private func layOver(_ cards: [PeelCard]) {
        guard let surface else { return }
        let worn = cards.compactMap(PeelChrome.Worn.init), ids = Set(cards.map(\.card.id))
        for index in covers.indices { covers[index].cards.subtract(ids) }
        coversMade += 1
        covers.append(Cover(run: coversMade, cards: ids))
        changes.append { [self] _ in
            let covering = Set(sheets.sheets.filter { $0.phase == .covering }.map(\.card))
            surface.chrome.show(worn.filter { covering.contains($0.id) })
        }
        reach()
        // While refreshes are followed, the next one draws them.
        let drawsNow = link?.isPaused != false
        start()
        if drawsNow { draw(at: now) }
    }

    // MARK: Coming back

    /// Undo: brings the pictures of `cards` back to their slots, the newest first. Answers the cards
    /// whose slots stay empty until `landed`; the others are drawn at once.
    func bringBack(_ cards: [PeelCard], ui: UITweaks) -> Set<UUID> {
        self.ui = ui
        let moment = now
        var away = Set<UUID>(), entering: [PeelCard] = []
        for card in cards {
            let key = card.card.shot.key
            if materials.cancel(key) == true {
                surface?.chrome.fadeOut([card.card.id])
                continue
            }
            switch sheets.comeBack(key, as: card.card.id, at: moment) {
            case .uncovered: surface?.chrome.fadeOut([card.card.id])
            case .turned:
                away.insert(card.card.id)
                sheets.follow([card.card.id: .init(place: card.slot, width: card.size.width)], over: ui.peelRoomDuration, at: moment)
            case .none:
                away.insert(card.card.id)
                entering.append(card)
            }
        }
        let paces = PeelPace(ui)
        make(entering, returns: true, ui: ui, chance: { SIMD3(0.5, 0.5, 0.5 + Double($0) * 0.1) }) { [weak self] made in
            guard let self else { return }
            for (rank, (card, path)) in made.enumerated() {
                sheets.comeIn(card.card.id, card.card.shot.key, path: path, pace: paces, place: PeelPlace(card.slot), rank: rank,
                              at: now, seconds: pace)
            }
            reach()
            start()
        }
        if !sheets.isEmpty { reach(); start() }
        return away
    }

    /// The card's picture or drawing changed while its sheet was in the air.
    func redraw(_ card: Card, size: CGSize, ui: UITweaks) {
        guard let screen, sheets.sheet(of: card.shot.key)?.run.isLeaving != true else { return }
        materials.redraw(card, size: size, ui: ui, scale: screen.backingScaleFactor)
    }

    // MARK: Following the stack

    func follow(_ slots: [UUID: PeelSheets.Slot], over duration: Double) {
        guard isBusy else { return }
        sheets.follow(slots, over: duration, at: now)
        reach()
    }

    func scroll(by step: Double, _ slots: Set<UUID>) {
        guard isBusy else { return }
        scrolled += step
        sheets.scroll(by: SIMD2(0, step), slots)
        reach()
    }

    /// The stack closes: pictures on their way back turn round. Answers their cards, whose slots stay empty.
    func turnAway() -> Set<UUID> {
        var turned = materials.returning
        materials.cancelReturning()
        let moment = now
        for sheet in sheets.sheets where sheets.leaveAgain(sheet.card, at: moment) { turned.insert(sheet.card) }
        if !turned.isEmpty { reach() }
        return turned
    }

    /// Takes the sheets off the screen at once, or with `keepsLoose` all but those already lifted on their way out.
    func drop(keepsLoose: Bool = false) {
        guard isBusy else { return }
        materials.cancelAll()
        sheets.drop(at: now, keepsLoose: keepsLoose)
        makeChanges(drawn: false)
        surface?.chrome.fadeOut()
        if sheets.isEmpty { clear() }
    }

    // MARK: Making a sheet

    /// Makes the sheets of `cards` and hands over the ones still wanted. A card whose sheet could not be
    /// made leaves, or comes back, without one.
    private func make(_ cards: [PeelCard], returns: Bool, ui: UITweaks, chance: (Int) -> SIMD3<Double>,
                      then done: @escaping @MainActor @Sendable ([(PeelCard, PeelPath)]) -> Void) {
        guard let screen else {
            return DispatchQueue.main.async { [weak self] in self?.goWithout(Set(cards.map(\.card.id)), returns: returns) }
        }
        let scrolledBefore = scrolled
        materials.make(cards, returns: returns, ui: ui, screen: screen, chance: chance) { [weak self] ready, failed in
            guard let self else { return }
            let step = SIMD2(0, scrolled - scrolledBefore)
            if !ready.isEmpty { done(ready.map { ($0.moved(by: step), $1) }) }
            if !failed.isEmpty { goWithout(failed, returns: returns) }
        }
    }

    private func goWithout(_ cards: Set<UUID>, returns: Bool) {
        if returns { return cards.forEach(landed) }
        covered(cards)
        if !holdsSlots { letGo() }
    }

    // MARK: Frames

    private func start() {
        rest?.cancel()
        guard let link, link.isPaused else { return }
        last = 0
        link.isPaused = false
    }

    @objc private func tick(_ link: CADisplayLink) {
        period = link.duration
        step(to: link.targetTimestamp)
    }

    /// Draws the frame that will be on screen at `time`.
    func step(to time: TimeInterval) {
        let before = last > 0 ? last : time
        last = time
        let hasPiece = !waiting.isEmpty
        if sheets.isCovering { waitForCover(at: time) }
        // A sheet over a card that draws itself again stays until that card has reached the screen.
        let events = sheets.step(to: time, from: before, settles: changes.isEmpty && surface?.isHandingOver != true)
        for id in events.landed { changes.append { [self] _ in landed(id) } }
        for key in events.gone where sheets.sheet(of: key) == nil { materials.remove(key) }
        if sheets.isEmpty { makeChanges(drawn: false) } else { draw(at: time) }
        // The stack does one thing in a refresh, once its frame is on its way.
        if events.letGo, !holdsSlots { letGo() } else if hasPiece { waiting.removeFirst()() }
        if sheets.isEmpty { clear() }
    }

    /// No sheet is left: the last frame of them goes, and with nothing else to do the refreshes stop.
    private func clear() {
        if isRunning { surface?.clear() } else { finish() }
    }

    /// Starts the covering sheets once they are on screen over their cards.
    private func waitForCover(at time: TimeInterval) {
        let covering = Set(sheets.sheets.filter { $0.phase == .covering }.map(\.card))
        covers.removeAll { $0.cards.isDisjoint(with: covering) }
        for index in covers.indices {
            covers[index].ticks.asked += 1
            if covers[index].isDrawn { covers[index].ticks.drawn += 1 }
        }
        for cover in covers where cover.mayLeave { sheets.begin(cover.cards, at: time, seconds: pace) }
        covers.removeAll(where: \.mayLeave)
        let ids = sheets.leave(at: time)
        guard !ids.isEmpty else { return }
        surface?.frames.start(time)
        changes.append { [self] _ in
            surface?.chrome.fadeOut(ids)
            covered(ids)
            if !holdsSlots { letGo() }
        }
    }

    private func makeChanges(drawn: Bool) {
        let due = changes
        changes = []
        due.forEach { $0(drawn) }
    }

    private func draw(at time: TimeInterval) {
        guard let surface, !surface.isHandingOver, !sheets.isEmpty else { return }
        let fade = fade()
        let drawings = sheets.fromLowest.compactMap { sheet -> PeelDrawing? in
            guard let material = materials[sheet.key] else { return nil }
            let look = sheets.look(of: sheet, at: time, seconds: pace)
            return PeelDrawing(shape: look.shape, place: look.place, scale: look.scale, dim: look.dim, mesh: material.mesh, picture: material.picture,
                               castsShadow: look.castsShadow, touching: look.touching, loose: look.loose, fade: fade)
        }
        let runs = Set(covers.filter { !$0.isDrawn }.map(\.run))
        guard sheets.isCovering, !runs.isEmpty else {
            return surface.draw(drawings, surround: surround, with: changes.isEmpty ? nil : takeChanges())
        }
        let make = takeChanges()
        surface.draw(drawings, surround: surround, shown: { [weak self] in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.mark(runs, \.isShown) } }
        }) { [weak self] drawn in
            if drawn { self?.mark(runs, \.isDrawn) }
            make(drawn)
        }
    }

    private func mark(_ runs: Set<Int>, _ flag: WritableKeyPath<Cover, Bool>) {
        for index in covers.indices where runs.contains(covers[index].run) { covers[index][keyPath: flag] = true }
    }

    /// The changes waiting now, for a frame to make.
    private func takeChanges() -> Change {
        let due = changes
        changes = []
        return { drawn in due.forEach { $0(drawn) } }
    }

    /// Makes the layer reach everything the sheets will pass over.
    private func reach() {
        guard let surface else { return }
        let from = now, drop = surround.shadowDrop
        var area = CGRect.null
        for sheet in sheets.sheets {
            guard let material = materials[sheet.key] else { continue }
            for sample in 0...Self.samples {
                let shape: SheetShape, place: SIMD2<Double>
                if sheet.phase == .covering {
                    shape = sheet.run.path.shape(at: sheet.run.path.total * Double(sample) / Double(Self.samples))
                    place = sheet.place.target
                } else {
                    let time = from + Self.reachSeconds * Double(sample) / Double(Self.samples)
                    shape = sheet.run.shape(at: time)
                    place = sheet.place.at(time)
                }
                area = area.union(PeelDrawing.shadowFrame(of: shape, mesh: material.mesh, place: place, scale: max(1, sheet.width.target.x), drop: drop))
            }
            let place = sheet.place.at(from)
            area = area.union(CGRect(x: place.x - material.mesh.size.width / 2, y: place.y - material.mesh.size.height / 2,
                                     width: material.mesh.size.width, height: material.mesh.size.height))
        }
        if !area.isNull { surface.cover(area.insetBy(dx: -Self.reachMargin, dy: -Self.reachMargin)) }
    }

    private static let samples = 12
    private static let reachSeconds = 0.8
    private static let reachMargin: CGFloat = 24

    private func finish() {
        materials.removeAll()
        covers = []
        guard let surface, link?.isPaused == false || !surface.area.isEmpty else { return }
        link?.isPaused = true
        last = 0
        surface.clear()
        let frames = surface.frames, period = period
        surface.frames = PeelFrames()
        // Metal tells of the last frames after the display has shown them.
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.reportSeconds) {
            MainActor.assumeIsolated {
                Log.write("[peel] \(frames.summary(period: period)) rate=\(Int((1 / max(period, 1e-3)).rounded())) \(surface.gpuTimes.take())")
            }
        }
        let rest = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self, !self.isRunning else { return }
                self.surface?.releaseMemory()
                if let renderer = PeelRenderer.shared { renderer.frames.async { renderer.releaseMemory() } }
            }
        }
        self.rest = rest
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.restSeconds, execute: rest)
        emptied()
    }
}
