import AppKit

/// What a flight is planned from: the pins as live ink has them, and the screen their card is on.
extension SentPinsFlight.Pin {
    @MainActor static func of(_ sent: [LiveInk.SentPin], tint: PinGel.Tint, style: PinStyle) -> [SentPinsFlight.Pin] {
        sent.compactMap { pin in
            pin.mark.livePin.map {
                let square = $0.square(style)
                return SentPinsFlight.Pin(number: pin.entry.number, square: square,
                                          tip: PinGel.Corner(right: $0.tip.x > square.midX, bottom: $0.tip.y > square.midY),
                                          area: $0.area, tint: pin.tint ?? tint)
            }
        }
    }
}

extension SentPinsMotion.Room {
    @MainActor init(round point: CGPoint, card: CGRect?) {
        self.init(bounds: NSScreen.screens.map { StateReport.flipped($0.frame) }.first { $0.contains(point) } ?? .infinite, card: card)
    }
}
