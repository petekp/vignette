import QuartzCore

/// What a pin wears lies over the glass of every pin, so where the glass of a pin drawn after it covers it, it is cut away.
extension PinLayer {
    /// The outline of what covers part of a pin, in the pin's own coordinates.
    struct Cover: Equatable {
        let rect: CGRect
        let radius: CGFloat, corner: PinGel.Corner, cornerRadius: CGFloat

        /// The rounded rect, each corner `radius` round but `corner`, which is `cornerRadius` round.
        var path: CGPath {
            let r = min(radius, rect.width / 2, rect.height / 2)
            func rounding(_ each: PinGel.Corner) -> CGFloat { each == corner ? min(max(cornerRadius, 0), r) : r }
            let topLeft = CGPoint(x: rect.minX, y: rect.minY), topRight = CGPoint(x: rect.maxX, y: rect.minY)
            let bottomRight = CGPoint(x: rect.maxX, y: rect.maxY), bottomLeft = CGPoint(x: rect.minX, y: rect.maxY)
            let path = CGMutablePath()
            path.move(to: CGPoint(x: rect.midX, y: rect.minY))
            path.addArc(tangent1End: topRight, tangent2End: bottomRight, radius: rounding(.topRight))
            path.addArc(tangent1End: bottomRight, tangent2End: bottomLeft, radius: rounding(.bottomRight))
            path.addArc(tangent1End: bottomLeft, tangent2End: topLeft, radius: rounding(.bottomLeft))
            path.addArc(tangent1End: topLeft, tangent2End: topRight, radius: rounding(.topLeft))
            path.closeSubpath()
            return path
        }
    }

    /// What its mask was cut from.
    struct Covering: Equatable {
        var covers: [Cover] = []
        var worn = CGRect.zero
    }

    /// Each pin's face in the order the pins are drawn, with the outermost shape of its glass.
    typealias Stack = [(face: PinLayer, glass: PinGel.Shape)]

    static func hideCovered(_ stack: Stack) {
        let places = stack.map(\.glass.outside)
        for (index, pin) in stack.enumerated() {
            let worn = pin.face.worn.applying(pin.face.placed)
            pin.face.lie(under: places.indices.dropFirst(index + 1).filter { places[$0].intersects(worn) }.map { stack[$0].glass })
        }
    }

    private func lie(under shapes: [PinGel.Shape]) {
        let toOwn = shapes.isEmpty ? .identity : placed.inverted()
        let covers = shapes.compactMap { $0.cover(toOwn) }
        let covering = covers.isEmpty ? Covering() : Covering(covers: covers, worn: worn)
        guard covering != self.covering else { return }
        let isNew = self.covering == nil && fade == nil
        self.covering = covering
        let paths = covers.map(\.path)
        // A pin that rises or sinks over it a little would otherwise make it blink.
        let shownFrom = fade?.isHidden == true ? 0.6 : 0.5
        hideNumber(Self.shareLeft(of: numberFrame, under: paths) < shownFrom, fades: !isNew)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        guard let first = paths.first else {
            root.mask = nil
            return
        }
        let mask = root.mask as? CAShapeLayer ?? CAShapeLayer()
        // Room for the shadows of what it wears.
        let whole = worn.insetBy(dx: -worn.height, dy: -worn.height)
        mask.path = CGPath(rect: whole, transform: nil).subtracting(paths.dropFirst().reduce(first) { $0.union($1) })
        mask.contentsScale = scale
        root.mask = mask
    }

    private var numberFrame: CGRect { number.path?.boundingBoxOfPath ?? logo.frame }

    /// The share of `frame` that none of `covers` lies over, from a grid of points in it.
    private static func shareLeft(of frame: CGRect, under covers: [CGPath]) -> CGFloat {
        guard !covers.isEmpty, !frame.isNull, !frame.isEmpty else { return 1 }
        let columns = 12, rows = 6
        let left = (0..<columns * rows).count { index in
            let point = CGPoint(x: frame.minX + frame.width * (CGFloat(index % columns) + 0.5) / CGFloat(columns),
                                y: frame.minY + frame.height * (CGFloat(index / columns) + 0.5) / CGFloat(rows))
            return !covers.contains { $0.contains(point) }
        }
        return CGFloat(left) / CGFloat(columns * rows)
    }

    /// What is left of a number under another pin can read as another number, such as the 4 of "4 · 5" beside a 6.
    private func hideNumber(_ hidden: Bool, fades: Bool) {
        guard hidden != (fade?.isHidden ?? false) else { return }
        let share = fade?.share ?? Tween(initial: 1, ticks: .inkClock) { [weak self] in self?.showNumber($0) }
        fade = (share, hidden)
        if fades { share.animate(to: hidden ? 0 : 1, duration: 0.15 * Settings.shared.fadeScale) } else { share.set(hidden ? 0 : 1) }
    }

    /// Shows its number as much as `other` shows the same pin's, and goes on with its fade.
    func takeNumber(of other: PinLayer) {
        let isHidden = other.fade?.isHidden ?? false
        let share = Tween(initial: other.fade?.share.value ?? 1, ticks: .inkClock) { [weak self] in self?.showNumber($0) }
        fade = (share, isHidden)
        showNumber(share.value)
        share.animate(to: isHidden ? 0 : 1, duration: 0.15 * Settings.shared.fadeScale)
    }

    func showNumber(_ share: CGFloat) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for layer in [number, logo] { layer.opacity = Float(min(max(share, 0), 1)) }
        CATransaction.commit()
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
