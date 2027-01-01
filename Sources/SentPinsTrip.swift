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

    /// The longest the pins wait for their card to come up once they may leave.
    private static let longestWait: CFTimeInterval = 1
    /// How long after the flight the pins wait for a card that is not drawn or does not stand still.
    private static let longestAstir: CFTimeInterval = 1
    private static let fade: CFTimeInterval = 0.15
    /// How long the pins take to turn round in the air.
    private static let turn: CFTimeInterval = 0.15

    let request: String
    private(set) var sent: [LiveInk.SentPin]
    private unowned let liveInk: LiveInk
    private unowned let cards: ThumbnailController
    private let markStyle: MarkStyle
    private let over: (SentPinsTrip) -> Void
    private var phase = Phase.ready
    /// Nil when nothing flies.
    private var copies: SentPinsCopies?
    private var flight: SentPinsFlight
    /// How far into the flight they are, at full motion, and how fast that goes: 1 on the way out and -1 on the way back.
    private var time: Double = 0
    private var rate: Double = 1
    private var landing: SentPinsCardPlace
    /// How much of the thinking light the pin on the card has: all of it while the session works, and none otherwise.
    private var lit: (value: CGFloat, velocity: CGFloat) = (0, 0)
    /// What the windows moved while the pins were away, eased out on the way back.
    private var strays: [SentPinsFollower] = []
    /// When the person sent the comment, or nil while they still write it.
    private var since: CFTimeInterval?
    /// Since when the comment is on disk with its card, so its pins may leave.
    private var mayLeaveSince: CFTimeInterval?
    /// The card's size at rest.
    private var cardSize: CGSize?
    /// The send was taken back, and the pins fly back.
    private(set) var isTakenBack = false
    private var leavingCard = SentPinsCardMask.Leaving()
    private var last: CFTimeInterval?
    private var released = false
    /// The card draws the pins, or is taking them over, in `out` and as they fade: a copy on a panel over the card would come apart from
    /// it as it moves.
    private var isOnCard = false { didSet { cards.pinsHold.set(request, crosses: isOnCard) } }
    /// How far the pins have crossed from the panels to the card, while the card has a copy. The panels take the pins back at once, as the card may
    /// go, and the card's copy goes a refresh later: the display can show one window's commit a refresh after another's.
    private var crossing: SentPinsCrossing?
    /// How strongly the copies show, but for the crossing.
    private var strength = SentPinsPanel.allButClear { didSet { showPanels() } }
    /// The send was taken back while the pins were not ready to leave their windows.
    private var turnsBackOnceReady = false
    /// The pins the send's picture leaves out, which go back too.
    private var leftOut: [LiveInk.SentPin] = []

    init(_ request: String, _ sent: [LiveInk.SentPin], landingTint: PinGel.Tint, liveInk: LiveInk, cards: ThumbnailController,
         since: CFTimeInterval?, over: @escaping (SentPinsTrip) -> Void) {
        self.request = request
        self.sent = sent
        self.liveInk = liveInk
        self.cards = cards
        self.since = since
        self.over = over
        markStyle = Settings.shared.data.ui.markStyle
        landing = SentPinsCardPlace(cards.sentPinsTip(request) ?? sent[0].mark.livePin?.tip ?? .zero)
        // The pins are kept clear of each other on the first refresh, not in Send's own turn, which shows the card.
        flight = SentPinsFlight(SentPinsFlight.Pin.of(sent, tint: landingTint, style: markStyle.pin), landing: landing.place, landingTint: landingTint, style: markStyle.pin,
                                in: SentPinsMotion.Room(round: landing.place, card: nil), springs: SentPinsLanding(Settings.shared.data.ui),
                                leaving: SentPinsLeaving(Settings.shared.data.ui))
    }

    var ids: Set<Mark.ID> { Set(sent.map(\.entry.id)) }
    private var pinsNow: [SentPinsFlight.Pin] { SentPinsFlight.Pin.of(sent, tint: flight.landingTint, style: markStyle.pin) }
    private var motion: Double { Settings.shared.motionScale }

    /// Draws the copies over the pins, all but clear. False when they do not fly.
    func getReady() -> Bool {
        guard motion > 0, sent.allSatisfy({ $0.tint != nil }) else { return false }
        copies = SentPinsCopies()
        run()
        return true
    }

    /// The comment has the pins `sent` now, sent at `since` or still being written. False when they do not fly.
    func change(to sent: [LiveInk.SentPin], since: CFTimeInterval?) -> Bool {
        guard case .ready = phase, copies?.coverTheScreens == true, motion > 0, sent.allSatisfy({ $0.tint != nil }) else { return false }
        if sent.map(\.entry.number) == self.sent.map(\.entry.number) { copies?.willMove(sent.count) } else { copies?.drawAgain() }
        (self.sent, self.since) = (sent, since)
        run()
        return true
    }

    private func run() { SentPinsClock.shared.run(self) { [weak self] in self?.step(at: $0) ?? [] } }

    /// The comment is on disk, and its pins land in `tint`. They leave once their card has a place, their copies are drawn and
    /// the popover is gone. False: they fade in place.
    func takeOff(landingTint tint: PinGel.Tint) -> Bool {
        flight.landingTint = tint
        guard copies != nil || getReady() else {
            phase = .landed
            return false
        }
        mayLeaveSince = CACurrentMediaTime()
        return true
    }

    /// The comment was not sent after all, and its pins never left.
    func stay() { end() }

    /// The send can no longer be taken back.
    func release() {
        released = true
        if case .landed = phase { end() }
    }

    private var areDrawn: Bool { copies?.areShown(sent.count) ?? false }

    // MARK: Each refresh

    private func step(at now: CFTimeInterval) -> [PinGel] {
        // A late frame does not make the pins jump the way they missed.
        let passed = min(last.map { max(now - $0, 0) } ?? 0, 0.05)
        last = now
        copies?.refreshed()
        if !isOnCard { hideOnCard() }
        let speed = motion > 0 ? passed / motion : .infinity
        light(for: passed)
        switch phase {
        case .ready: getReady(at: now)
        case .out: flyOut(by: speed, passed: passed)
        case .back: flyBack(by: speed, passed: passed)
        case .fading(let from, let then):
            time = min(max(time + rate * speed, 0), flight.length)
            let left = 1 - (now - from) / max(Self.fade * Settings.shared.fadeScale, 0.001)
            strength = Float(min(max(left, 0), 1))
            crossing?.step(for: passed, apart: landing.lag, isAwaited: cards.pinsHold.isAwaited)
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
        showPanels()
        guard isOnCard, let crossing else { return placeInPanels(look, light) }
        let onCard = SentPinsCornerView.drawing(request)?.land(look, tip: flight.landing, light: light, strength: crossing.onCard) ?? []
        return onCard + (crossing.isOnPanel ? placeInPanels(look, light) : [])
    }

    private func showPanels() {
        let share = isOnCard ? crossing?.onPanel ?? 1 : 1
        copies?.show(strength * share)
    }

    private func hideOnCard() {
        guard crossing != nil else { return }
        crossing = nil
        SentPinsCornerView.drawing(request)?.showInFlightsPlace(false)
    }

    private func moment() -> (look: SentPinsLook, light: CommentPinLook.Light) {
        flight.landing = landing.place
        var look = flight.look(at: time)
        look.hiddenBy = flight.isBehind(at: time) ? cardInFront : nil
        // The copies' first drawings are made one a refresh, while the pins on the windows still show.
        if case .ready = phase { look.flyers = look.flyers.filter { copies?.hasTurn($0.key) == true } }
        var light = LivePinLight.thinking(at: CACurrentMediaTime() - LiveMarksLayer.thinkingEpoch, still: false)
        light.brightness *= look.light * lit.value
        return (look, light)
    }

    /// The card as it is drawn now, which goes its own way once the send is taken back.
    private var cardInFront: SentPinsCardMask.Card? {
        let tip = isTakenBack ? leavingCard.ahead(SentPinsCornerView.drawing(request)?.tipOnScreen, at: last ?? 0) : landing.isDrawn ? landing.card : nil
        guard let tip, let cardSize else { return nil }
        return SentPinsCardMask.Card(tip: tip, size: cardSize)
    }

    private func placeInPanels(_ look: SentPinsLook, _ light: CommentPinLook.Light) -> [PinGel] {
        let own = flight.pins.map(\.number)
        return copies?.place(look, light: light, own: own, markStyle: markStyle) ?? []
    }

    private func getReady(at now: CFTimeInterval) {
        sent = sent.map { liveInk.shown($0) ?? $0 }
        let tip = cards.sentPinsTip(request)
        if let tip { landing = SentPinsCardPlace(tip) }
        let card = cards.sentPinsCardFrame(request)
        cardSize = card?.size
        let pins = pinsNow, room = SentPinsMotion.Room(round: landing.place, card: card)
        if pins != flight.pins || landing.place != flight.landing || room != flight.room {
            flight = SentPinsFlight(pins, landing: landing.place, landingTint: flight.landingTint, style: markStyle.pin, in: room,
                                    springs: flight.springs, leaving: flight.leaving)
        }
        let madeSpares = copies?.makeSpares() ?? false
        for _ in 0..<SentPinsCopies.sparesARefresh { SentPinsCornerView.drawing(request)?.makeSpare() }
        guard areDrawn else { return }
        if since == nil, !madeSpares { return SentPinsClock.shared.afterStep { [self] in rest() } }
        if turnsBackOnceReady { return SentPinsClock.shared.afterStep { [self] in turnBack() } }
        guard let mayLeaveSince, now - (since ?? 0) >= PopoverMotion.clearTime else { return }
        guard tip != nil else {
            if now - mayLeaveSince > Self.longestWait {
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

    /// The copies wait, drawn, while the person writes.
    private func rest() { if since == nil { SentPinsClock.shared.run(self, nil) } }

    /// Two commits, the copies first, so a frame that falls between them shows the pins twice rather than not at all.
    private func leaveWindows() {
        strength = 1
        CATransaction.flush()
        liveInk.sentPinsTookOff(ids)
        CATransaction.flush()
    }

    private func flyOut(by speed: Double, passed: Double) {
        guard motion > 0 else { return fade { [self] in land() } }
        rate = min(rate + speed * 2 / Self.turn, 1)
        let before = time
        time += rate * speed
        if before == 0, let since { Log.write("[live-ink] pins moved request=\(request) ms=\(Int((CACurrentMediaTime() - since) * 1000)) way=\(flight.isBehind(at: time) ? "round" : "straight")") }
        let past = (time - flight.length) * motion
        guard let rest = cards.sentPinsTip(request) else { return fade { [self] in land() } }
        let was = landing.place
        cardSize = cards.sentPinsCardFrame(request)?.size ?? cardSize
        let ahead = cards.sentPinsAhead(request, at: last ?? CACurrentMediaTime())
        landing.move(with: (SentPinsCornerView.drawing(request)?.tipOnScreen).map { CGPoint(x: $0.x + ahead.dx, y: $0.y + ahead.dy) }, rest: rest, for: passed)
        if isOnCard {
            crossing?.step(for: passed, apart: landing.lag, isAwaited: cards.pinsHold.isAwaited)
            if crossing?.isOver == true { SentPinsClock.shared.afterStep { [self] in cards.pinsHold.set(request, crosses: false) } }
            // The pins' ways go along whole, so a card that moves turns nothing in the landing.
            for index in flight.pins.indices { flight.pins[index].move(from: was, to: landing.place) }
        }
        if cards.sentPinsStandAside(request) {
            if past > -Self.fade { fade { [self] in land() } }
            return
        }
        for hit in flight.hits(after: before, by: time) { cards.sentPinHits(request, hit) }
        if !isOnCard {
            // From the touch on, so no push takes the card from under the pins before they have crossed. The card's own springs still move it.
            let staysThere = landing.isOnCard && !landing.restMoves && cards.sentPinsCardRests(request)
            cards.pinsHold.set(request, crosses: staysThere && time >= flight.allIn)
            if canCross { (isOnCard, crossing) = (true, SentPinsCrossing()) }
        }
        guard past >= 0 else { return }
        if crossing?.isOver == true {
            SentPinsClock.shared.afterStep { [self] in land() }
        } else if !isOnCard, past > Self.longestAstir {
            fade { [self] in land() }
        }
    }

    /// Whether the panels' copy and the card's would look like one pin: the display can show the two windows refreshes apart, so
    /// both the card and the pins stand still, or all but.
    private var canCross: Bool {
        guard cardIsStill, flight.isAllButStill(at: time), let corner = SentPinsCornerView.drawing(request) else { return false }
        return time >= flight.length || corner.hasRoom(for: moment().look)
    }

    private var cardIsStill: Bool { landing.isOnCard && landing.isStill && cards.sentPinsCardRests(request) }

    /// The panels draw every pin again, where the card has them now.
    private func takeFromCard() {
        guard isOnCard else { return }
        isOnCard = false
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
        (isOnCard, crossing) = (false, nil)
        strength = SentPinsPanel.allButClear
        CATransaction.flush()
        cards.sentPinsLanded(request)
        phase = .landed
        if released { end() }
    }

    // MARK: Taking the send back

    /// Don't send: the pins fly back to where they were on their windows, from wherever they are. Called before the card goes.
    /// Those still on their windows stay there, and are unsent once the copies can cover the change.
    func turnBack(with leftOut: [LiveInk.SentPin]) {
        guard !isOver else { return }
        self.leftOut = leftOut
        turnBack()
    }

    private func turnBack() {
        released = true
        let canFly = motion > 0 && copies?.coverTheScreens == true
        switch phase {
        case .ready:
            let someAreInSight = sent.contains { liveInk.shown($0) != nil }
            guard canFly, someAreInSight else {
                liveInk.sentPinsTookOff(ids)
                return putBackAtOnce()
            }
            guard areDrawn else {
                turnsBackOnceReady = true
                return
            }
            rate = -1
            leaveWindows()
        case .landed where canFly:
            guard let corner = SentPinsCornerView.drawing(request), let tip = corner.tipOnScreen else { return putBackAtOnce() }
            // The pointer on the card hides its pins, and the copies fade in as they leave.
            let areHidden = cards.sentPinsStandAside(request)
            landing = SentPinsCardPlace(tip)
            time = areHidden ? flight.allIn : flight.length
            rate = -1
            lit = (corner.lit, 0)
            PinGel.draw(place())
            strength = areHidden ? 0 : 1
            crossing = .done
            CATransaction.flush()
        case .landed:
            return putBackAtOnce()
        case .out, .back, .fading, .over:
            takeFromCard()
        }
        guard canFly else { return putBackAtOnce() }
        let left = flight.pins.map(\.square.origin)
        sent = liveInk.putBack(sent, held: true, with: leftOut)
        guard !sent.isEmpty else { return fadeAway() }
        flight.pins = pinsNow
        strays = zip(left, flight.pins).map { SentPinsFollower(CGPoint(x: $0.x - $1.square.minX, y: $0.y - $1.square.minY)) }
        copies?.drawAgain()
        isTakenBack = true
        phase = .back
        run()
    }

    private func putBackAtOnce() {
        _ = liveInk.putBack(sent, held: false, with: leftOut)
        end()
    }

    private func flyBack(by speed: Double, passed: Double) {
        rate = max(rate - speed * 2 / Self.turn, -1)
        time = min(max(time + rate * speed, 0), flight.length)
        // They may have been fading out over their card when they were called back.
        strength = min(strength + Float(passed / Self.fade), 1)
        for (index, pin) in sent.enumerated() {
            guard let shown = liveInk.shown(pin) else { return fadeAway() }
            sent[index] = shown
        }
        var pins = pinsNow
        for index in pins.indices {
            strays[index].follow(.zero, for: passed)
            pins[index].move(from: .zero, to: strays[index].place)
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
        run()
    }

    private var isOver: Bool { if case .over = phase { true } else { false } }

    private func end() {
        guard !isOver else { return }
        phase = .over
        cards.pinsHold.set(request, crosses: false)
        SentPinsClock.shared.run(self, nil)
        copies?.close()
        copies = nil
        if !isOnCard { hideOnCard() }
        over(self)
    }
}
