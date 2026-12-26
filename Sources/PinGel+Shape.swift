import AppKit

extension PinGel {
    /// A corner of a box, with y down.
    enum Corner: Int {
        case topLeft, topRight, bottomRight, bottomLeft

        init(right: Bool, bottom: Bool) {
            self = bottom ? (right ? .bottomRight : .bottomLeft) : (right ? .topRight : .topLeft)
        }
    }

    struct Shape: Equatable {
        var rect: CGRect
        var radius: CGFloat
        /// The corner drawn square, as a teardrop's tip is.
        var sharp: Corner?
        /// The rod's width along the box's edge, or nil for the box itself.
        var rod: CGFloat?
        /// The radius of the dome on the box's top, in pt; a rod has none.
        var dome: CGFloat = 0
        var tint: Tint
        /// Whether a `bordered` layer's border runs round it. A selected pin's ring and teardrop have
        /// none, since theirs would fill the gap between them.
        var bordered = true

        static func body(of teardrop: PinTeardrop, dome: CGFloat, tint: Tint) -> Shape {
            let square = teardrop.square
            let tip = Corner(right: teardrop.tip.x > square.midX, bottom: teardrop.tip.y > square.midY)
            return Shape(rect: square, radius: min(square.width, square.height) / 2, sharp: tip, rod: nil, dome: dome, tint: tint)
        }

        /// A rod `width` wide centred on `rect`'s edge, square at its inner corners.
        static func outline(_ rect: CGRect, width: CGFloat, tint: Tint) -> Shape {
            Shape(rect: rect, radius: 0, sharp: nil, rod: width, tint: tint)
        }

        func offsetBy(dx: CGFloat, dy: CGFloat) -> Shape {
            var moved = self
            moved.rect = rect.offsetBy(dx: dx, dy: dy)
            return moved
        }
    }
}
