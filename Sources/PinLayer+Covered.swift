import QuartzCore

/// What a pin wears lies over the glass of every pin, so where the glass of a pin drawn after it covers it, it is cut away.
extension PinLayer {
    /// The outline of what covers part of a pin, from the corner of the pin's square.
    struct Cover: Equatable {
        let rect: CGRect
        let radius: CGFloat, corner: PinGel.Corner, cornerRadius: CGFloat

        @MainActor var path: CGPath { PinHoverCard.outline(of: rect, radius: radius, corner: corner, cornerRadius: cornerRadius) }
    }

    /// Each pin's face in the order the pins are drawn, with the outermost shape of its glass.
    typealias Stack = [(face: PinLayer, glass: PinGel.Shape)]

    static func hideCovered(_ stack: Stack) {
        let places = stack.map(\.glass.outside)
        for (index, pin) in stack.enumerated() {
            let over = places.indices.dropFirst(index + 1).filter { places[$0].intersects(places[index]) }
            pin.face.lie(under: over.map { stack[$0].glass })
        }
    }

    private func lie(under shapes: [PinGel.Shape]) {
        let covers = shapes.compactMap { $0.cover(from: root.bounds.origin) }
        guard covers != self.covers else { return }
        self.covers = covers
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        guard let first = covers.first else {
            root.mask = nil
            return
        }
        let mask = root.mask as? CAShapeLayer ?? CAShapeLayer()
        let over = covers.dropFirst().reduce(first.path) { $0.union($1.path) }
        // Wider than anything the pin wears, its answering agent's dot and their shadows among it.
        let whole = covers.reduce(CGRect.zero) { $0.union($1.rect) }.insetBy(dx: -100, dy: -100)
        mask.path = CGPath(rect: whole, transform: nil).subtracting(over)
        root.mask = mask
    }
}

extension PinGel.Shape {
    /// The rect its outer edge fills.
    var outside: CGRect { rect.insetBy(dx: -(rod ?? 0) / 2, dy: -(rod ?? 0) / 2) }

    /// The outline of its outer edge, in the view's coordinates. A rod's edge is half its width out from its box, and as much
    /// rounder at each corner.
    @MainActor var outline: CGPath? { cover(from: .zero)?.path }

    /// `shift` moves it, to a hundredth of a point, so pins that move together keep the same one.
    fileprivate func cover(from shift: CGPoint) -> PinLayer.Cover? {
        guard let sharp else { return nil }
        func near(_ value: CGFloat) -> CGFloat { shift == .zero ? value : (value * 100).rounded() / 100 }
        let half = (rod ?? 0) / 2, place = outside
        return PinLayer.Cover(rect: CGRect(x: near(place.minX + shift.x), y: near(place.minY + shift.y), width: near(place.width), height: near(place.height)),
                              radius: near(radius + half), corner: sharp, cornerRadius: near(sharpRadius + half))
    }
}
