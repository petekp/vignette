import QuartzCore

/// What a pin wears lies over the glass of every pin, so where the glass of a pin drawn after it covers it, it is cut away.
extension PinLayer {
    /// The outline of what covers part of a pin, in the pin's own coordinates.
    struct Cover: Equatable {
        let rect: CGRect
        let radius: CGFloat, corner: PinGel.Corner, cornerRadius: CGFloat

        @MainActor var path: CGPath { PinHoverCard.outline(of: rect, radius: radius, corner: corner, cornerRadius: cornerRadius) }
    }

    /// What its mask was cut from.
    struct Covering: Equatable {
        var covers: [Cover] = []
        var worn = CGRect.zero
    }

    /// Each pin's face in the order the pins are drawn, with the outermost shape of its glass, or nil for one drawn flat.
    typealias Stack = [(face: PinLayer, glass: PinGel.Shape?)]

    static func hideCovered(_ stack: Stack) {
        let places = stack.map { $0.glass?.outside ?? .null }
        for (index, pin) in stack.enumerated() {
            let worn = pin.face.worn.applying(pin.face.placed)
            pin.face.lie(under: places.indices.dropFirst(index + 1).filter { places[$0].intersects(worn) }.compactMap { stack[$0].glass })
        }
    }

    private func lie(under shapes: [PinGel.Shape]) {
        let toOwn = shapes.isEmpty ? .identity : placed.inverted()
        let covers = shapes.compactMap { $0.cover(toOwn) }
        let covering = covers.isEmpty ? Covering() : Covering(covers: covers, worn: worn)
        guard covering != self.covering else { return }
        self.covering = covering
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        guard let first = covers.first else {
            root.mask = nil
            return
        }
        let mask = root.mask as? CAShapeLayer ?? CAShapeLayer()
        // Room for the shadows of what it wears.
        let whole = worn.insetBy(dx: -worn.height, dy: -worn.height)
        mask.path = CGPath(rect: whole, transform: nil).subtracting(covers.dropFirst().reduce(first.path) { $0.union($1.path) })
        mask.contentsScale = scale
        root.mask = mask
    }
}

extension PinGel.Shape {
    /// The rect its outer edge fills.
    var outside: CGRect { rect.insetBy(dx: -(rod ?? 0) / 2, dy: -(rod ?? 0) / 2) }

    /// Its place and its corners, `scale` times as large.
    func scaled(by scale: CGFloat) -> PinGel.Shape {
        var scaled = self
        scaled.rect = rect.applying(CGAffineTransform(scaleX: scale, y: scale))
        (scaled.radius, scaled.sharpRadius) = (radius * scale, sharpRadius * scale)
        return scaled
    }

    /// The outline of its outer edge, in the view's coordinates.
    @MainActor var outline: CGPath? { cover(.identity)?.path }

    /// Its outer edge through `transform`, to a hundredth of a point, so pins that move together keep the same one. A rod's
    /// edge is half its width out from its box, and as much rounder at each corner.
    fileprivate func cover(_ transform: CGAffineTransform) -> PinLayer.Cover? {
        guard let sharp else { return nil }
        func near(_ value: CGFloat) -> CGFloat { (value * 100).rounded() / 100 }
        let half = (rod ?? 0) / 2, place = outside.applying(transform)
        return PinLayer.Cover(rect: CGRect(x: near(place.minX), y: near(place.minY), width: near(place.width), height: near(place.height)),
                              radius: near((radius + half) * transform.a), corner: sharp, cornerRadius: near((sharpRadius + half) * transform.a))
    }
}
