import AppKit

/// Every send whose pins are in the air, or could still be taken back, by request.
@MainActor
final class SentPinsTrips {
    private let liveInk: LiveInk
    private let cards: ThumbnailController
    private var trips: [String: SentPinsTrip] = [:]

    init(liveInk: LiveInk, cards: ThumbnailController) {
        self.liveInk = liveInk
        self.cards = cards
    }

    /// The comment's pins go on `shot`'s card, which is up or coming up. False when they do not fly there, and are to
    /// fade where they are.
    func send(_ request: String, _ sent: [LiveInk.SentPin], to shot: Screenshot, canTakeBack: Bool) -> Bool {
        var pins = SentPins(request: request, numbers: sent.map(\.entry.number), tint: landingTint(on: shot))
        cards.carry(pins, on: shot)
        let trip = SentPinsTrip(request, sent, landingTint: pins.tint, liveInk: liveInk, cards: cards) { [weak self] in self?.trips[$0.request] = nil }
        trips[request] = trip
        let flies = trip.takeOff()
        if flies {
            pins.landsAt = CACurrentMediaTime() + (LiveMarksLayer.thinkingFade + SentPinsMotion.alone) * Settings.shared.motionScale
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

    func release(_ request: String) { trips[request]?.release() }

    /// Called before the card of `request` goes. Answers whether its comments are then on their windows. Words sent with
    /// no pin have no trip and no window, and an ask stopped early has no trip since its pins never left.
    func turnBack(_ request: String, stoppedEarly: Bool) -> Bool {
        let hasPlaces = trips[request] != nil || stoppedEarly
        trips[request]?.turnBack()
        cards.dropSentPins(request)
        return hasPlaces && liveInk.isOn
    }
}
