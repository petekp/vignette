import AppKit
import QuartzCore

/// One sent comment's pins on their way from their windows to the comment's card, and back if the person takes the send back.
/// While they are in the air these copies are the only ones that can be seen: the pins on the windows go in the frame the
/// copies show. The card draws the landing, and the copies go as it begins.
@MainActor
final class SentPinsTrip {
    private enum Phase {
        /// The copies are drawn over the pins, all but clear, until the display has shown them.
        case ready
        case out
        /// The card draws the pins. The copies wait, all but clear, in case the send is taken back.
        case landed
        case back
        /// The copies fade: the card or the window they fly to is out of sight.
        case fading(from: CFTimeInterval, then: () -> Void)
        case over
    }

    /// What a commit takes to reach the display, in refreshes, as `PinHandOff` counts them.
    private static let refreshes = 6
    /// How many of the pictures its drawings need a panel makes in each refresh before the pins take off.
    private static let sparesARefresh = 2
    /// The longest the pins wait for their card to come up.
    private static let longestWait: CFTimeInterval = 1
    /// How long after the flight the pins wait for a card that is not drawn.
    private static let longestUndrawn: CFTimeInterval = 1
    private static let fade: CFTimeInterval = 0.15
    /// How long before the first pin touches the card the card begins to draw it, so the panels' copy is gone by then.
    private static let cardLead: Double = 0.05
    /// How many refreshes both draw the pins as one takes them over from the other. The display can show one window's commit a refresh
    /// after another's that was made later.
    private static let overlap = 1
    /// How long the pins take to turn round in the air.
    private static let turn: CFTimeInterval = 0.15

    let request: String
    private(set) var sent: [LiveInk.SentPin]
    private unowned let liveInk: LiveInk
    private unowned let cards: ThumbnailController
    private let markStyle: MarkStyle
    private let over: (SentPinsTrip) -> Void
    private var phase = Phase.ready
    private var panels: [SentPinsPanel] = []
    private var flight: SentPinsFlight
    /// How far into the flight they are, at full motion, and how fast that goes: 1 on the way out and -1 on the way back.
    private var time: Double = 0
    private var rate: Double = 1
    private var landing: Landing
    /// How much of the thinking light the pin on the card has: all of it while the session works, and none otherwise.
    private var lit: (value: CGFloat, velocity: CGFloat) = (0, 0)
    /// What the windows moved while the pins were away, eased out on the way back.
    private var strays: [Follower] = []
    private var began: CFTimeInterval = CACurrentMediaTime()
    private var last: CFTimeInterval?
    private var drawn = 0
    private var released = false
    /// The card draws the pin on it, in `out` and as they fade: a copy on a panel over the card would come apart from it as it moves.
    private var isOnCard = false
    /// The refreshes since the card took the pins over or gave them back, up to `overlap`.
    private var sinceHandOver = SentPinsTrip.overlap
    /// The send was taken back while the pins were not ready to leave their windows.
    private var turnsBackOnceReady = false

    init(_ request: String, _ sent: [LiveInk.SentPin], landingTint: PinGel.Tint, liveInk: LiveInk, cards: ThumbnailController,
         over: @escaping (SentPinsTrip) -> Void) {
        self.request = request
        self.sent = sent
        self.liveInk = liveInk
        self.cards = cards
        self.over = over
        markStyle = Settings.shared.data.ui.markStyle
        landing = Landing(cards.sentPinsTip(request) ?? sent[0].mark.livePin?.tip ?? .zero)
        // The pins are kept clear of each other on the first refresh, not in Send's own turn, which shows the card.
        flight = SentPinsFlight(Self.pins(sent, tint: landingTint, style: markStyle.pin), landing: landing.place, landingTint: landingTint, style: markStyle.pin,
                                in: Self.room(round: landing.place, card: nil), springs: SentPinsLanding(Settings.shared.data.ui))
    }

    private static func room(round point: CGPoint, card: CGRect?) -> SentPinsMotion.Room {
        .init(bounds: NSScreen.screens.map { StateReport.flipped($0.frame) }.first { $0.contains(point) } ?? .infinite, card: card)
    }

    private static func pins(_ sent: [LiveInk.SentPin], tint: PinGel.Tint, style: PinStyle) -> [SentPinsFlight.Pin] {
        sent.compactMap { pin in
            pin.mark.livePin.map {
                let square = $0.square(style)
                return SentPinsFlight.Pin(number: pin.entry.number, square: square,
                                          tip: PinGel.Corner(right: $0.tip.x > square.midX, bottom: $0.tip.y > square.midY),
                                          area: $0.area, tint: pin.tint ?? tint)
            }
        }
    }

    private var ids: Set<Mark.ID> { Set(sent.map(\.entry.id)) }
    private var motion: Double { Settings.shared.motionScale }

    /// The pins leave as soon as their card has a place. False when they do not fly, so they fade where they are.
    func takeOff() -> Bool {
        guard motion > 0, sent.allSatisfy({ $0.tint != nil }) else {
            phase = .landed
            return false
        }
        panels = NSScreen.screens.map(SentPinsPanel.init)
        SentPinsClock.shared.run(self) { [weak self] in self?.step(at: $0) ?? [] }
        return true
    }

    /// The send can no longer be taken back.
    func release() {
        released = true
        if case .landed = phase { end() }
    }

    /// Whether the display has shown each copy.
    private var areDrawn: Bool { drawn > Self.refreshes + sent.count + 1 }

    /// Whether the copies can take the windows' pins' place: those lose their thinking light first, which the copies do not have.
    private func canLeaveWindows(at now: CFTimeInterval) -> Bool { areDrawn && now - began >= LiveMarksLayer.thinkingFade * motion }

    // MARK: Each refresh

    private func step(at now: CFTimeInterval) -> [PinGel] {
        // A late frame does not make the pins jump the way they missed.
        let passed = min(last.map { max(now - $0, 0) } ?? 0, 0.05)
        last = now
        drawn += 1
        if sinceHandOver < Self.overlap {
            sinceHandOver += 1
            if sinceHandOver == Self.overlap, !isOnCard { SentPinsCornerView.drawing(request)?.showInFlightsPlace(false) }
        }
        let speed = motion > 0 ? passed / motion : .infinity
        light(for: passed)
        switch phase {
        case .ready: getReady(at: now)
        case .out: flyOut(by: speed, passed: passed)
        case .back: flyBack(by: speed, passed: passed)
        case .fading(let from, let then):
            time = min(max(time + rate * speed, 0), flight.length)
            let left = 1 - (now - from) / max(Self.fade * Settings.shared.fadeScale, 0.001)
            panels.forEach { $0.strength = Float(min(max(left, 0), 1)) }
            if left <= 0 { SentPinsClock.shared.afterStep(then) }
        case .landed, .over: return []
        }
        return place()
    }

    /// The light comes and goes as it does on the card. A send that was taken back has none.
    private func light(for passed: Double) {
        let isBack = if case .back = phase { true } else { false }, isReady = if case .ready = phase { true } else { false }
        let wanted: CGFloat = !isBack && cards.sentPinsAreLit(request) ? 1 : 0
        guard !isReady else { return lit = (wanted, 0) }
        lit = Tween.spring(value: lit.value, velocity: lit.velocity, target: wanted, settling: LiveMarksLayer.thinkingFade * Settings.shared.fadeScale, dt: passed)
    }

    private func place() -> [PinGel] {
        let (look, light) = moment()
        let areInPanels = !isOnCard || sinceHandOver < Self.overlap
        return (isOnCard ? placeOnCard(look, light) : []) + placeInPanels(areInPanels ? look : look.inTheAir, light)
    }

    private func moment() -> (look: SentPinsLook, light: CommentPinLook.Light) {
        flight.landing = landing.place
        var look = flight.look(at: time)
        // The copies' first drawings are made one a refresh, while the pins on the windows still show.
        if case .ready = phase { look.flyers = look.flyers.filter { $0.key < drawn } }
        var light = LivePinLight.thinking(at: CACurrentMediaTime() - LiveMarksLayer.thinkingEpoch, still: false)
        light.brightness *= look.light * lit.value
        return (look, light)
    }

    private func placeInPanels(_ look: SentPinsLook, _ light: CommentPinLook.Light) -> [PinGel] {
        let own = flight.pins.map(\.number)
        return panels.flatMap { $0.place(look, light: light, own: own, markStyle: markStyle) }
    }

    private func placeOnCard(_ look: SentPinsLook, _ light: CommentPinLook.Light) -> [PinGel] {
        SentPinsCornerView.drawing(request)?.land(look, tip: flight.landing, light: light) ?? []
    }

    private func getReady(at now: CFTimeInterval) {
        sent = sent.map { liveInk.shown($0) ?? $0 }
        let tip = cards.sentPinsTip(request)
        if let tip { landing = Landing(tip) }
        let pins = Self.pins(sent, tint: flight.landingTint, style: markStyle.pin), room = Self.room(round: landing.place, card: cards.sentPinsCardFrame(request))
        if pins != flight.pins || landing.place != flight.landing || room != flight.room {
            flight = SentPinsFlight(pins, landing: landing.place, landingTint: flight.landingTint, style: markStyle.pin, in: room,
                                    springs: flight.springs)
        }
        // One a refresh is too few for many pins, whose last would make theirs in the air.
        for panel in panels {
            for _ in 0..<Self.sparesARefresh { _ = panel.makeSpare() }
        }
        for _ in 0..<Self.sparesARefresh { SentPinsCornerView.drawing(request)?.makeSpare() }
        guard canLeaveWindows(at: now) else { return }
        if turnsBackOnceReady { return SentPinsClock.shared.afterStep { [self] in turnBack() } }
        guard tip != nil else {
            if now - began > Self.longestWait {
                SentPinsClock.shared.afterStep { [self] in
                    liveInk.fadeSentPins(ids)
                    land()
                }
            }
            return
        }
        phase = .out
        cards.sentPinsLand(request, at: now + flight.length * motion)
        SentPinsClock.shared.afterStep { [self] in leaveWindows() }
    }

    /// Two commits, the copies first, so a frame that falls between them shows the pins twice rather than not at all.
    private func leaveWindows() {
        panels.forEach { $0.strength = 1 }
        CATransaction.flush()
        liveInk.sentPinsTookOff(ids)
        CATransaction.flush()
    }

    private func flyOut(by speed: Double, passed: Double) {
        guard motion > 0 else { return fade { [self] in land() } }
        rate = min(rate + speed * 2 / Self.turn, 1)
        time += rate * speed
        let past = (time - flight.length) * motion
        guard let rest = cards.sentPinsTip(request) else { return fade { [self] in land() } }
        let was = landing.place
        landing.move(with: SentPinsCornerView.drawing(request)?.tipOnScreen, rest: rest, for: passed)
        if isOnCard {
            // The pins' ways go along whole, so a card that moves turns nothing in the landing.
            for index in flight.pins.indices { flight.pins[index].square = flight.pins[index].square.offsetBy(dx: landing.place.x - was.x, dy: landing.place.y - was.y) }
        }
        if cards.sentPinsStandAside(request) {
            if past > -Self.fade { fade { [self] in land() } }
            return
        }
        if !isOnCard, landing.isOnCard, time >= flight.times.lands[0] - Self.cardLead { SentPinsClock.shared.afterStep { [self] in giveToCard() } }
        guard past >= 0 else { return }
        if landing.isOnCard { SentPinsClock.shared.afterStep { [self] in land() } } else if past > Self.longestUndrawn { fade { [self] in land() } }
    }

    /// The card draws the pins from here on, once the last of them has reached it and its window has room for them all.
    private func giveToCard() {
        guard case .out = phase, !isOnCard, let corner = SentPinsCornerView.drawing(request) else { return }
        let (look, light) = moment()
        guard corner.hasRoom(for: look) else { return }
        isOnCard = true
        sinceHandOver = 0
        PinGel.draw(placeOnCard(look, light))
        CATransaction.flush()
    }

    /// The panels draw every pin again, where the card has them now.
    private func takeFromCard() {
        guard isOnCard else { return }
        isOnCard = false
        sinceHandOver = 0
        PinGel.draw(place())
        CATransaction.flush()
    }

    private func fade(then: @escaping () -> Void) { phase = .fading(from: last ?? CACurrentMediaTime(), then: then) }

    /// The card's own pins show, and then the copies go.
    private func land() {
        guard !isOver else { return }
        SentPinsClock.shared.run(self, nil)
        SentPinsCornerView.drawing(request)?.showInFlightsPlace(true)
        CATransaction.flush()
        panels.forEach { $0.strength = SentPinsPanel.allButClear }
        CATransaction.flush()
        cards.sentPinsLanded(request)
        (isOnCard, sinceHandOver) = (false, Self.overlap)
        phase = .landed
        if released { end() }
    }

    // MARK: Taking the send back

    /// Don't send: the pins fly back to where they were on their windows, from wherever they are. Called before the card goes.
    /// Those still on their windows stay there, and are unsent once the copies can cover the change.
    func turnBack() {
        guard !isOver else { return }
        released = true
        let screens = NSScreen.screens.map(\.frame)
        let canFly = motion > 0 && !panels.isEmpty && panels.map(\.frame) == screens
        switch phase {
        case .ready:
            let someAreInSight = sent.contains { liveInk.shown($0) != nil }
            guard canFly, someAreInSight else {
                liveInk.sentPinsTookOff(ids)
                return putBackAtOnce()
            }
            guard canLeaveWindows(at: CACurrentMediaTime()) else {
                turnsBackOnceReady = true
                return
            }
            rate = -1
            leaveWindows()
        case .landed where canFly:
            guard let corner = SentPinsCornerView.drawing(request), let tip = corner.tipOnScreen else { return putBackAtOnce() }
            // The pointer on the card hides its pins, and the copies fade in as they leave.
            let areHidden = cards.sentPinsStandAside(request)
            landing = Landing(tip)
            time = areHidden ? flight.allIn : flight.length
            rate = -1
            lit = (corner.lit, 0)
            PinGel.draw(place())
            panels.forEach { $0.strength = areHidden ? 0 : 1 }
            sinceHandOver = 0
            CATransaction.flush()
        case .landed:
            return putBackAtOnce()
        case .out, .back, .fading, .over:
            takeFromCard()
        }
        guard canFly else { return putBackAtOnce() }
        let left = flight.pins.map(\.square.origin)
        sent = liveInk.putBack(sent, held: true)
        guard !sent.isEmpty else { return fadeAway() }
        let pins = Self.pins(sent, tint: flight.landingTint, style: markStyle.pin)
        flight.pins = pins
        strays = zip(left, flight.pins).map { Follower(CGPoint(x: $0.x - $1.square.minX, y: $0.y - $1.square.minY)) }
        drawn = 0
        phase = .back
        SentPinsClock.shared.run(self) { [weak self] in self?.step(at: $0) ?? [] }
    }

    private func putBackAtOnce() {
        _ = liveInk.putBack(sent, held: false)
        end()
    }

    private func flyBack(by speed: Double, passed: Double) {
        rate = max(rate - speed * 2 / Self.turn, -1)
        time = min(max(time + rate * speed, 0), flight.length)
        // They may have been fading out over their card when they were called back.
        panels.forEach { $0.strength = min($0.strength + Float(passed / Self.fade), 1) }
        for (index, pin) in sent.enumerated() {
            guard let shown = liveInk.shown(pin) else { return fadeAway() }
            sent[index] = shown
        }
        var pins = Self.pins(sent, tint: flight.landingTint, style: markStyle.pin)
        for index in pins.indices {
            strays[index].follow(.zero, for: passed)
            pins[index].square = pins[index].square.offsetBy(dx: strays[index].place.x, dy: strays[index].place.y)
        }
        flight.pins = pins
        guard time <= 0, areDrawn, strays.allSatisfy({ hypot($0.place.x, $0.place.y) < 0.5 }) else { return }
        SentPinsClock.shared.afterStep { [self] in
            liveInk.showPutBack(ids)
            CATransaction.flush()
            end()
        }
    }

    /// A window they go back to is out of sight: they fade, and are on it when it shows again.
    private func fadeAway() {
        liveInk.showPutBack(ids)
        fade { [self] in end() }
        SentPinsClock.shared.run(self) { [weak self] in self?.step(at: $0) ?? [] }
    }

    private var isOver: Bool { if case .over = phase { true } else { false } }

    private func end() {
        guard !isOver else { return }
        phase = .over
        SentPinsClock.shared.run(self, nil)
        for panel in panels {
            panel.orderOut(nil)
            panel.close()
        }
        panels = []
        if sinceHandOver < Self.overlap, !isOnCard { SentPinsCornerView.drawing(request)?.showInFlightsPlace(false) }
        over(self)
    }
}

/// Where the pins land: the card's corner as the screen draws it, so a card that moves carries them with it. While the card is
/// not drawn it is the card's place at rest.
private struct Landing {
    private(set) var place: CGPoint
    /// How far `place` is from the card, springing to nothing. It takes up the jump as the card is first drawn.
    private var apart = Follower(.zero)
    private var isDrawn = false

    init(_ place: CGPoint) { self.place = place }

    mutating func move(with drawn: CGPoint?, rest: CGPoint, for time: Double) {
        let card = drawn ?? rest
        if !isDrawn || drawn == nil { apart.place = CGPoint(x: place.x - card.x, y: place.y - card.y) }
        isDrawn = drawn != nil
        apart.follow(.zero, for: time)
        place = CGPoint(x: card.x + apart.place.x, y: card.y + apart.place.y)
    }

    var isOnCard: Bool { isDrawn && hypot(apart.place.x, apart.place.y) <= SentPinsLanding.still }
}

/// A point that follows another that may move or jump, as a spring with no bounce does.
private struct Follower {
    var place: CGPoint
    private var speed = CGVector.zero
    private static let stiffness: CGFloat = 30

    init(_ place: CGPoint) { self.place = place }

    mutating func follow(_ target: CGPoint, for time: Double) {
        let w = Self.stiffness, t = CGFloat(time), decay = exp(-w * t)
        func step(_ x: CGFloat, _ v: CGFloat) -> (CGFloat, CGFloat) { ((x + (v + w * x) * t) * decay, (v - w * (v + w * x) * t) * decay) }
        let (x, dx) = step(place.x - target.x, speed.dx), (y, dy) = step(place.y - target.y, speed.dy)
        place = CGPoint(x: target.x + x, y: target.y + y)
        speed = CGVector(dx: dx, dy: dy)
    }
}
