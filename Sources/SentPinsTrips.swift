import AppKit

/// Every send whose pins are in the air, or could still be taken back, by request.
@MainActor
final class SentPinsTrips {
    private let liveInk: LiveInk
    private let cards: ThumbnailController
    private var trips: [String: SentPinsTrip] = [:]
    /// The pins of a send that its picture does not show, while it can be taken back. None fly.
    private var leftOut: [String: [LiveInk.SentPin]] = [:]

    init(liveInk: LiveInk, cards: ThumbnailController) {
        self.liveInk = liveInk
        self.cards = cards
    }

    /// Draws the copies of a comment's pins over them, so they can leave the moment their card is up. The person sent it at `since`, or
    /// still writes it. False when they do not fly.
    func getReady(_ request: String, _ sent: [LiveInk.SentPin], since: CFTimeInterval?) -> Bool {
        if let trip = trips[request] {
            if trip.change(to: sent, since: since) { return true }
            trip.stay()
        }
        let trip = trip(request, sent, landingTint: .pin(.person, resolved: false, over: .zero, backdrop: nil, markStyle: Settings.shared.data.ui.markStyle), since: since)
        guard trip.getReady() else { return false }
        trips[request] = trip
        return true
    }

    /// The pins of a comment that was not sent after all stay where they are.
    func stay(_ request: String) { trips[request]?.stay() }

    private func trip(_ request: String, _ sent: [LiveInk.SentPin], landingTint: PinGel.Tint, since: CFTimeInterval?) -> SentPinsTrip {
        SentPinsTrip(request, sent, landingTint: landingTint, liveInk: liveInk, cards: cards, since: since) { [weak self] trip in
            self?.trips[trip.request] = nil
            if trip.isTakenBack { self?.cards.dropSentPins(trip.request) }
        }
    }

    /// The comment's pins go on `shot`'s card, which is up or coming up, but for `hidden`, which its picture does not show. False when they
    /// do not fly there, and are to fade where they are.
    func send(_ request: String, _ sent: [LiveInk.SentPin], leavingOut hidden: [LiveInk.SentPin] = [], to shot: Screenshot, canTakeBack: Bool) -> Bool {
        if canTakeBack, !hidden.isEmpty { leftOut[request] = hidden }
        guard !sent.isEmpty else { return false }
        var pins = SentPins(request: request, numbers: sent.map(\.entry.number), tint: landingTint(on: shot))
        cards.carry(pins, on: shot)
        if let ready = trips[request], ready.ids != Set(sent.map(\.entry.id)) { ready.stay() }
        let trip = trips[request] ?? trip(request, sent, landingTint: pins.tint, since: CACurrentMediaTime())
        trips[request] = trip
        let flies = trip.takeOff(landingTint: pins.tint)
        if flies {
            pins.landsAt = CACurrentMediaTime() + SentPinsMotion.alone * Settings.shared.motionScale
            cards.carry(pins, on: shot)
        } else if Settings.shared.motionScale == 0 {
            pins.fadesInFrom = CACurrentMediaTime()
            cards.carry(pins, on: shot)
        }
        if !canTakeBack { trip.release() }
        return flies
    }

    /// The edge that stands out from what is behind the card's corner now. The pins keep it while they are there.
    private func landingTint(on shot: Screenshot) -> PinGel.Tint {
        let style = Settings.shared.data.ui.markStyle, side = style.pin.side, tip = cards.sentPinsTip(on: shot) ?? .zero
        let square = CGRect(x: tip.x, y: tip.y - side, width: side, height: side)
        return .pin(.person, resolved: false, over: square, backdrop: InkBackdrop.shared.brightness(around: tip, reading: tip), markStyle: style)
    }

    func release(_ request: String) {
        leftOut[request] = nil
        trips[request]?.release()
    }

    /// Called before the card of `request` goes, which shows `pins`. Answers whether all its comments are then on their windows. Words
    /// sent with no pin have no trip and no window, and an ask stopped early has no trip since its pins never left.
    func turnBack(_ request: String, of pins: Set<Mark.ID>, stoppedEarly: Bool) -> Bool {
        let hidden = leftOut.removeValue(forKey: request) ?? [], trip = trips[request]
        let comeBack = (trip?.ids ?? []).union(hidden.map(\.entry.id))
        let hasPlaces = stoppedEarly || !comeBack.isEmpty && pins.isSubset(of: comeBack)
        if let trip { trip.turnBack(with: hidden) } else if !hidden.isEmpty { _ = liveInk.putBack(hidden, held: false) }
        // A pin that goes back behind its card needs to know where the card is as it leaves.
        if trips[request]?.isTakenBack == true { cards.sentPinsLeave(request) } else { cards.dropSentPins(request) }
        return hasPlaces && liveInk.isOn
    }
}
