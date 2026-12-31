import AppKit

/// A sent comment's pins on their card (`SentPins`), kept by the card's file until the session's work on the comment is
/// done, so a card that leaves and comes back still has them.
extension ThumbnailController {
    func sentPinsFile(_ request: String) -> ScreenshotKey? { model.sentPins.first { $0.value.request == request }?.key }

    private func change(_ request: String, _ change: (inout SentPins) -> Void) {
        guard let file = sentPinsFile(request), var pins = model.sentPins[file] else { return }
        change(&pins)
        if model.sentPins[file] != pins { model.sentPins[file] = pins }
    }

    /// The pins of the send `pins.request` go on `shot`'s card.
    func carry(_ pins: SentPins, on shot: Screenshot) { model.sentPins[shot.key] = pins }

    /// Their flight took off, and lands about `time`.
    func sentPinsLand(_ request: String, at time: TimeInterval) {
        change(request) { if $0.landsAt != nil { $0.landsAt = time } }
    }

    /// Their flight is over: the card draws them, and a fold that was to begin when they landed begins now.
    func sentPinsLanded(_ request: String) {
        let now = CACurrentMediaTime()
        change(request) { pins in
            pins.landsAt = nil
            if case .folding(let from) = pins.phase, from < now { pins.phase = .folding(from: now) }
        }
        endFold(request)
    }

    /// The session holds the comment for a turn that has not started, or that turn started.
    func sentPins(_ request: String, queued: Bool) {
        change(request) { pins in
            if pins.phase == (queued ? .working : .queued) { pins.phase = queued ? .queued : .working }
        }
    }

    /// The session waits on the person, or went on.
    func sentPins(_ request: String, wait: Bool) {
        change(request) { pins in
            if pins.phase == .working || pins.phase == .waiting { pins.phase = wait ? .waiting : .working }
        }
    }

    /// The session did what the comment asked, and `shot`'s card says so: the pins fold back on it. Called before the
    /// card comes up, so it comes up with them. When it answers several sends, the pins of the first whose own card was not
    /// deleted fold, and the others' go.
    func foldSentPins(_ requests: [String], on shot: Screenshot) {
        func isThere(_ file: ScreenshotKey) -> Bool { !isLeaving(file) && FileManager.default.fileExists(atPath: file.path) }
        let folding = requests.first { sentPinsFile($0).map { $0 == shot.key || isThere($0) } ?? false }
        for request in requests where request != folding { dropSentPins(request) }
        guard let request = folding, let file = sentPinsFile(request), var pins = model.sentPins[file] else { return }
        if case .folding = pins.phase { return }
        // A card that slides in is there before its pins fold.
        let begins = max(CACurrentMediaTime() + (isSeen(shot) ? 0 : ui.expandDuration), pins.landsAt ?? 0)
        pins.phase = .folding(from: begins)
        if file != shot.key { model.sentPins[file] = nil }
        model.sentPins[shot.key] = pins
        endFold(request)
    }

    /// Lets the pins go once they have folded back, unless the fold begins later than it was to.
    private func endFold(_ request: String) {
        guard let file = sentPinsFile(request), let phase = model.sentPins[file]?.phase, case .folding(let from) = phase else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + from - CACurrentMediaTime() + SentPins.foldLength) { [weak self] in
            guard let self, let file = sentPinsFile(request), let pins = model.sentPins[file], pins.phase == phase, pins.landsAt == nil else { return }
            model.sentPins[file] = nil
        }
    }

    /// The turn failed, was stopped or was lost sight of: the pins stay, unlit, and leave with the card. `says` puts the
    /// notice of it on the card, and a card it brings back has its pins, unlit. With no card after that, in the column or
    /// in the annotator, the pins go.
    func endSentPins(_ request: String, says: () -> Void = {}) {
        change(request) { pins in
            switch pins.phase {
            case .working, .queued, .waiting: pins.phase = .ended
            case .ended, .folding: break
            }
        }
        let file = sentPinsFile(request), pins = file.flatMap { model.sentPins[$0] }
        says()
        guard let file, let pins else { return }
        let hasCard = run.key == file || model.cards.contains { $0.shot.key == file }
        // A new column drops the ended pins of the cards it replaces, this one's old card too.
        model.sentPins[file] = hasCard ? model.sentPins[file] ?? pins : nil
    }

    /// Whether the thinking light runs in a send's pins, or is to once they are on the card.
    func sentPinsAreLit(_ request: String) -> Bool { sentPinsFile(request).flatMap { model.sentPins[$0]?.phase.isLit } ?? false }

    /// A send was taken back, and its pins fly back while its card goes, which draws them no more.
    func sentPinsLeave(_ request: String) {
        change(request) { ($0.phase, $0.landsAt) = (.ended, .infinity) }
    }

    func dropSentPins(_ request: String) {
        if let file = sentPinsFile(request) { model.sentPins[file] = nil }
    }

    /// Where the tip of a send's pins is on its card at rest, in global top-left points, or nil with the card off the screen.
    func sentPinsTip(_ request: String) -> CGPoint? {
        sentPinsCard(request).flatMap { sentPinsTip(on: $0) }
    }

    func sentPinsTip(on shot: Screenshot) -> CGPoint? { card(for: shot).flatMap { sentPinsTip(on: $0) } }

    private func sentPinsTip(on card: Card) -> CGPoint? {
        restingFrame(of: card).map { CGPoint(x: $0.minX + SentPinsCornerView.tip.x, y: $0.minY + SentPinsCornerView.tip.y) }
    }

    private func restingFrame(of card: Card) -> CGRect? {
        guard visible, run.key != card.shot.key else { return nil }
        return StateReport.flipped(cardFrame(of: card))
    }

    /// The card a send's pins are on, at rest, in global top-left points, or nil with it off the screen.
    func sentPinsCardFrame(_ request: String) -> CGRect? { sentPinsCard(request).flatMap { restingFrame(of: $0) } }

    /// The card shows its controls, and its pins are out of their way.
    func sentPinsStandAside(_ request: String) -> Bool {
        sentPinsCard(request).map { CardState(of: $0, in: model).hidesPins } ?? true
    }

    /// Nothing that the stack began carries the card a send's pins are on. A push that waits for pins to cross has given the card
    /// a lift that does not go yet.
    func sentPinsCardRests(_ request: String) -> Bool {
        sentPinsCard(request).map { (pinsHold.isAwaited || abs(model.drawnLift($0.id).distance) < 0.5) && !model.offscreen.contains($0.id) } ?? false
    }

    /// A pin of a send reached its card, which gives.
    func sentPinHits(_ request: String, _ hit: SentPinsFlight.Hit) {
        guard let card = sentPinsCard(request) else { return }
        let size = restingFrame(of: card)?.size ?? card.size
        landed(on: card.id, StackPush.Knock(hit.velocity, weight: hit.weight * ui.sentPinWeight, at: Self.pinTip(on: size), on: size))
    }

    /// How far the springs under the card move the pins' tip in the refresh that shows `time`. SwiftUI draws that at the end of this turn.
    func sentPinsAhead(_ request: String, at time: TimeInterval) -> CGVector {
        guard let card = sentPinsCard(request), let size = restingFrame(of: card)?.size else { return .zero }
        model.squeeze.step(to: time)
        return model.squeeze.press(on: card.id).ahead(at: Self.pinTip(on: size))
    }

    /// The pins' tip from the middle of a card of `size`, with y down.
    private static func pinTip(on size: CGSize) -> CGVector {
        CGVector(dx: SentPinsCornerView.tip.x - size.width / 2, dy: SentPinsCornerView.tip.y - size.height / 2)
    }

    private func sentPinsCard(_ request: String) -> Card? {
        sentPinsFile(request).flatMap { file in model.cards.first { $0.shot.key == file } }
    }
}
