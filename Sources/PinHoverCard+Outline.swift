import AppKit

extension PinHoverCard {
    /// The card's outline: a rounded rect whose corner `sharp`, at the tip, is square, as the teardrop's
    /// is, in a space whose y runs down, so `bottom` is the greatest y.
    static func outline(of rect: CGRect, radius: CGFloat, sharp: (right: Bool, bottom: Bool)?) -> CGPath {
        let r = min(radius, rect.width / 2, rect.height / 2)
        let path = CGPath(roundedRect: rect, cornerWidth: r, cornerHeight: r, transform: nil)
        guard let sharp else { return path }
        let corner = CGRect(x: sharp.right ? rect.maxX - r : rect.minX, y: sharp.bottom ? rect.maxY - r : rect.minY, width: r, height: r)
        return path.union(CGPath(rect: corner, transform: nil))
    }

    /// A rounded rect whose corners are `radius` round but `corner`, which is `cornerRadius` round, in a space
    /// whose y runs down.
    static func outline(of rect: CGRect, radius: CGFloat, corner: PinGel.Corner, cornerRadius: CGFloat) -> CGPath {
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

    /// Cuts the glass to `outline` at `size` with its layer's corners, which reach the screen with the
    /// card's size.
    static func cut(_ glass: NSView, to size: CGSize, radius: CGFloat, sharp: (right: Bool, bottom: Bool)?) {
        glass.layer?.masksToBounds = true
        glass.layer?.cornerRadius = min(radius, size.width / 2, size.height / 2)
        glass.layer?.maskedCorners = glassCorners(roundingAllBut: sharp)
    }

    /// The glass's rounded corners, the corners of `outline`: all but `sharp`. The glass is an effect view,
    /// not flipped, so its layer's y runs up and the card's bottom is its least y.
    static func glassCorners(roundingAllBut sharp: (right: Bool, bottom: Bool)?) -> CACornerMask {
        let all: CACornerMask = [.layerMinXMinYCorner, .layerMaxXMinYCorner, .layerMinXMaxYCorner, .layerMaxXMaxYCorner]
        guard let sharp else { return all }
        let square: CACornerMask
        switch (sharp.right, sharp.bottom) {
        case (false, true): square = .layerMinXMinYCorner
        case (true, true): square = .layerMaxXMinYCorner
        case (false, false): square = .layerMinXMaxYCorner
        case (true, false): square = .layerMaxXMaxYCorner
        }
        return all.subtracting(square)
    }
}
