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

    /// The glass's mask, `outline` drawn in an image whose y runs down, as the card's does, stretched
    /// between its corners.
    static func mask(radius: CGFloat, sharp: (right: Bool, bottom: Bool)?) -> NSImage {
        let side = 2 * radius + 1
        let image = NSImage(size: NSSize(width: side, height: side), flipped: true) { rect in
            NSGraphicsContext.current?.cgContext.addPath(outline(of: rect, radius: radius, sharp: sharp))
            NSColor.black.setFill()
            NSGraphicsContext.current?.cgContext.fillPath()
            return true
        }
        image.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
        image.resizingMode = .stretch
        return image
    }
}
