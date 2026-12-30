import CoreGraphics

/// How a sent comment's pins look at one moment: in the air, or melted into one pin on the corner of their card.
struct SentPinsLook: Equatable {
    /// The number on the pin on the card: the first pin's own, and then how many there are.
    struct Count: Equatable {
        var number: Int
        var centre: CGPoint
        var opacity: CGFloat
        /// The share of its size it has.
        var size: CGFloat
    }

    /// A pin in the air. Each lies over the pins that land before it.
    struct Flyer: Equatable {
        var body: PinGel.Shape
        var opacity: CGFloat = 1
        /// The opacity of its number.
        var number: CGFloat
    }

    /// The areas' outlines, under the pins.
    var outlines: [PinGel.Shape] = []
    var outlined: CGFloat = 1
    /// The pin on the card, and then those that melt into it.
    var melted: [PinGel.Shape]
    var count: Count?
    /// How bright the thinking light is in the pin on the card, 0 to 1.
    var light: CGFloat = 0
    /// By their places in number order.
    var flyers: [Int: Flyer] = [:]

    /// Without the pins and the outlines that draw nothing in `area`.
    @MainActor func meeting(_ area: CGRect) -> SentPinsLook {
        let margin = PinGel.margins.atRest, reached = area.insetBy(dx: -margin, dy: -margin)
        var look = self
        look.outlines.removeAll { !$0.rect.intersects(reached) }
        look.flyers = flyers.filter { $0.value.body.filled.intersects(reached) }
        if !melted.contains(where: { $0.filled.intersects(reached) }) { (look.melted, look.count) = ([], nil) }
        return look
    }

    /// What the panels draw of a flight whose pin on the card is drawn by the card.
    var inTheAir: SentPinsLook {
        var look = self
        (look.melted, look.count, look.light) = ([], nil, 0)
        return look
    }

    /// What the card draws of it, moved from where the card was to `by` farther on.
    func onCard(movedBy by: CGVector) -> SentPinsLook {
        var look = self
        (look.outlines, look.flyers) = ([], [:])
        for index in look.melted.indices { look.melted[index].rect = look.melted[index].rect.offsetBy(dx: by.dx, dy: by.dy) }
        look.count?.centre.x += by.dx
        look.count?.centre.y += by.dy
        return look
    }

    /// The pin on the card `size` of its size, out of `tip`.
    func grown(to size: CGFloat, from tip: CGPoint) -> SentPinsLook {
        guard size < 1 else { return self }
        func placed(_ point: CGPoint) -> CGPoint { CGPoint(x: tip.x + (point.x - tip.x) * size, y: tip.y + (point.y - tip.y) * size) }
        var look = self
        for index in melted.indices {
            let rect = melted[index].rect
            look.melted[index].rect = CGRect(origin: placed(rect.origin), size: CGSize(width: rect.width * size, height: rect.height * size))
            look.melted[index].radius *= size
            look.melted[index].sharpRadius *= size
            look.melted[index].height *= size
        }
        if let count { look.count = Count(number: count.number, centre: placed(count.centre), opacity: count.opacity, size: count.size * size) }
        return look
    }
}
