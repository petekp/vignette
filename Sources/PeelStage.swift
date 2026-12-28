import AppKit
import QuartzCore
import simd

/// Runs the pictures of deleted cards: makes them, tells `PeelPlayer` how they move from here on, and follows
/// the refreshes to say when the stack may move on (`docs/rules/peel.md`). The frames do not wait for it.
@MainActor
final class PeelStage: NSObject {
    /// The sheets of these cards are on screen over them, so the stack stops drawing the cards.
    var covered: (Set<UUID>) -> Void = { _ in }
    /// Where the cards of the column are, for a sheet on its way back.
    var slots: () -> [UUID: PeelSheets.Slot] = { [:] }
    /// No sheet holds its slot any more.
    var letGo: () -> Void = {}
    /// This card's sheet lies flat on its slot, so the stack draws the card.
    var landed: (UUID) -> Void = { _ in }
    /// Nothing is in the air.
    var emptied: () -> Void = {}
    /// Where the column fades out at its ends: the top fade's start and end and the bottom one's.
    var fade: () -> SIMD4<Double> = { PeelDrawing.unfaded }

    private static let wornAtOnce = 2
    /// How long after the last sheet its drawing memory goes.
    private static let restSeconds = 0.5
    /// How long after the last sheet the frames are counted, so that the column has closed.
    private static let reportSeconds = 0.6

    private(set) var sheets = PeelSheets()
    private let materials = PeelMaterials()
    private var surface: PeelSurface?
    /// Follows the refreshes on the main thread, for what the stack does.
    private var link: ScreenLink?
    /// Has a frame drawn at each refresh, away from the main thread.
    private var clock: ScreenLink?
    private var display: NSNumber?
    private var screen: NSScreen? { display.flatMap { shown in NSScreen.screens.first { $0.displayNumber == shown } } }
    private var ui = UITweaks()
    private var launches = 0
    /// Changes of the stack that wait for the next frame, to reach the screen with it.
    private var changes: [PeelPlayer.Change] = []
    /// What the frames drawn now were told besides the sheets.
    private var told: (fade: SIMD4<Double>, seconds: Double)?
    private var waiting: [() -> Void] = []
    /// The covering sheets not yet known to be on screen, one for each delete.
    private var covers: [PeelCover] = []
    private var coversMade = 0
    /// How far the column has been scrolled by hand.
    private var scrolled = 0.0
    private var last: TimeInterval = 0
    private var period: CFTimeInterval = 1.0 / 60
    private var rest: DispatchWorkItem?
    private var surround: PeelSurround { PeelSurround(ui) }
    /// The moment the last frame was drawn for, which a change of course starts from.
    private var now: TimeInterval { link?.isPaused == false && last > 0 ? max(last, surface?.drawn ?? 0) : CACurrentMediaTime() }
    private var pace: Double { Settings.shared.motionScale }

    var isBusy: Bool { !sheets.isEmpty || materials.isMaking }
    /// The cards whose sheets are on their way back to a slot.
    var returning: Set<UUID> {
        materials.returning.union(sheets.sheets.filter(\.isReturning).map(\.card))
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
            stopFollowing()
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
            clock = surface.clock { [weak self] in self?.screen ?? NSScreen.main }
            clock?.isPaused = true
            if isRunning { start() }
        }
    }

    /// The stack has gone. The window follows once nothing is in the air.
    func stackGone() {
        guard !isRunning else { return }
        surface?.orderOut()
        stopFollowing()
    }

    private func stopFollowing() {
        for link in [link, clock] { link?.invalidate() }
        (link, clock) = (nil, nil)
    }

    // MARK: Leaving

    /// Peels the pictures of deleted cards off the stack, the newest first.
    func peel(_ cards: [PeelCard], ui: UITweaks) {
        self.ui = ui
        surface?.newRun()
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
            surface?.frames.made()
            layOver(made.map(\.0))
        }
        wear(cards)
    }

    /// The sheet of a card on its way back turns round again. False when it has none in the air.
    func leaveAgain(_ card: UUID) -> Bool {
        if materials.cancel(returning: card) { return true }
        guard sheets.leaveAgain(card, at: now) else { return false }
        play()
        return true
    }

    /// Takes the sheet of a card on its way back off the screen. False when it has none.
    func giveUp(_ card: UUID) -> Bool {
        if materials.cancel(returning: card) { return true }
        guard sheets.remove(returning: card) else { return false }
        if sheets.isEmpty { surface?.clear() } else { play() }
        return true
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
        covers.append(PeelCover(run: coversMade, cards: ids))
        drawCover(coversMade)
        changes.append(PeelPlayer.Change { [self] _ in
            let covering = Set(sheets.sheets.filter { $0.phase == .covering }.map(\.card))
            surface.chrome.show(worn.filter { covering.contains($0.id) })
        })
        play()
        // While refreshes are followed, the next one draws them.
        let drawsNow = link?.isPaused != false
        start()
        if drawsNow { surface.draw(at: now) }
    }

    /// Has a frame drawn with the covering sheets of `run` in it, and again when one could not be.
    private func drawCover(_ run: Int) {
        changes.append(PeelPlayer.Change(make: { [weak self] drawn in
            guard let self, let index = covers.firstIndex(where: { $0.run == run }) else { return }
            covers[index].isDrawn = drawn
            if !drawn, !covering(of: covers[index]).isEmpty { drawCover(run) }
        }, shown: { [weak self] in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self else { return }
                    if let index = self.covers.firstIndex(where: { $0.run == run }) { self.covers[index].isShown = true }
                    self.surface?.frames.covered()
                }
            }
        }))
    }

    /// The cards of `cover` whose sheets still lie over them.
    private func covering(of cover: PeelCover) -> Set<UUID> {
        cover.cards.intersection(sheets.sheets.filter { $0.phase == .covering }.map(\.card))
    }

    // MARK: Coming back

    /// Undo: brings the pictures of `cards` back to their slots, the newest first. Answers the cards
    /// whose slots stay empty until `landed`; the others are drawn at once.
    func bringBack(_ cards: [PeelCard], ui: UITweaks) -> Set<UUID> {
        self.ui = ui
        surface?.newRun()
        let moment = now
        var away = Set<UUID>(), entering: [PeelCard] = []
        for card in cards {
            let key = card.card.shot.key
            if materials.cancel(key) {
                surface?.chrome.fadeOut([card.card.id])
                continue
            }
            switch sheets.comeBack(key, as: card.card.id, at: moment) {
            case .uncovered: surface?.chrome.fadeOut([card.card.id])
            case .turned:
                away.insert(card.card.id)
                sheets.follow(slots().filter { $0.key == card.card.id }, over: ui.peelRoomDuration, at: moment)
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
            // The column can have moved while the sheets were being made.
            let cards = Set(made.map(\.0.card.id))
            sheets.follow(slots().filter { cards.contains($0.key) }, over: 0, at: now)
            play()
            start()
        }
        if !sheets.isEmpty { play(); start() }
        return away
    }

    /// The card's picture or drawing changed while its sheet was in the air.
    func redraw(_ card: Card, size: CGSize, ui: UITweaks) {
        guard let screen, sheets.sheet(of: card.shot.key)?.run.isLeaving != true else { return }
        materials.redraw(card, size: size, ui: ui, scale: screen.backingScaleFactor) { [weak self] in self?.play() }
    }

    // MARK: Following the stack

    func follow(_ slots: [UUID: PeelSheets.Slot], over duration: Double) {
        guard isBusy else { return }
        sheets.follow(slots, over: duration, at: now)
        play()
    }

    func scroll(by step: Double, _ slots: Set<UUID>) {
        guard isBusy else { return }
        scrolled += step
        sheets.scroll(by: SIMD2(0, step), slots)
        play()
    }

    /// The stack closes: pictures on their way back turn round. Answers their cards, whose slots stay empty.
    func turnAway() -> Set<UUID> {
        var turned = materials.returning
        materials.cancelReturning()
        let moment = now
        for sheet in sheets.sheets where sheets.leaveAgain(sheet.card, at: moment) { turned.insert(sheet.card) }
        if !turned.isEmpty { play() }
        return turned
    }

    /// Takes the sheets off the screen at once, or with `keepsLoose` all but those already lifted on their way out.
    func drop(keepsLoose: Bool = false) {
        guard isBusy else { return }
        materials.cancelAll()
        sheets.drop(at: now, keepsLoose: keepsLoose)
        makeChanges(drawn: false)
        surface?.chrome.fadeOut()
        if sheets.isEmpty { clear() } else { play() }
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
        clock?.isPaused = false
    }

    @objc private func tick(_ link: CADisplayLink) {
        period = link.duration
        step(to: link.targetTimestamp)
    }

    /// Moves the stack on to the frame that will be on screen at `time`, and asks for it.
    func step(to time: TimeInterval) {
        let before = last > 0 ? last : time
        last = time
        let hasPiece = !waiting.isEmpty
        if sheets.isCovering { waitForCover(at: time) }
        let events = sheets.step(to: time, from: before)
        for id in events.landed { changes.append(PeelPlayer.Change { [self] _ in if sheets.land(id) { landed(id) } }) }
        for key in events.gone where sheets.sheet(of: key) == nil { materials.remove(key) }
        if sheets.isEmpty {
            makeChanges(drawn: false)
        } else {
            let isTold = told.map { $0.fade == fade() && $0.seconds == pace } ?? false
            if !isTold || !changes.isEmpty || !events.gone.isEmpty { tell() }
            surface?.draw(at: time)
        }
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
        changes.append(PeelPlayer.Change { [self] _ in
            surface?.chrome.fadeOut(ids)
            covered(ids)
            if !holdsSlots { letGo() }
        })
    }

    /// The column drew a frame of its own, with cards still on their way to their slots when `moves`.
    func columnDrawn(moves: Bool) { surface?.frames.column(moves: moves) }

    /// Makes the changes that wait for a frame, without one.
    private func makeChanges(drawn: Bool) {
        let due = (surface?.takeChanges() ?? []) + changes
        changes = []
        for change in due { change.make(drawn) }
    }

    /// The sheets have changed course, or their place: the frames show it from here on.
    private func play() {
        guard !sheets.isEmpty else { return }
        reach()
        tell()
    }

    /// Gives the frames what they are drawn from, and the changes that go with the next one.
    private func tell() {
        guard let surface else { return }
        let fade = fade(), seconds = pace, due = changes
        changes = []
        told = (fade, seconds)
        surface.play(sheets, materials.all, surround: surround, fade: fade, seconds: seconds, with: due)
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
        clock?.isPaused = true
        last = 0
        told = nil
        surface.clear()
        let frames = surface.frames, period = period
        frames.end()
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.reportSeconds) {
            MainActor.assumeIsolated {
                Log.write("[peel] \(frames.summary(period: period)) rate=\(Int((1 / max(period, 1e-3)).rounded())) \(frames.gpuTimes.take())")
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
