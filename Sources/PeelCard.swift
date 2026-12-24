import CoreGraphics
import simd

/// A card whose picture is about to move, as the stack has it. Places are from the top left of the
/// stack's screen, y down.
struct PeelCard {
    let card: Card
    /// The card's size at the stack's width.
    let size: CGSize
    /// The centre of its slot.
    var slot: SIMD2<Double>
    /// Where the card is drawn now, and how fast it moves there.
    var centre: SIMD2<Double>
    var speed = SIMD2<Double>(repeating: 0)
    var scale = 1.0
    var dim = 0.0
    /// How the card was drawn, for the controls it wears; nil when they are not drawn.
    var state: CardState?
    var onTrash = false

    func moved(by step: SIMD2<Double>) -> PeelCard {
        var card = self
        card.slot += step
        card.centre += step
        return card
    }
}
