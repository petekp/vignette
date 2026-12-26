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
        /// How round `sharp` is all the same, as a tip is while it turns from one corner to another.
        var sharpRadius: CGFloat = 0
        /// The rod's width along the box's edge, or nil for the box itself.
        var rod: CGFloat?
        /// The radius of the dome on the box's top, in pt; a rod has none.
        var dome: CGFloat = 0
        var tint: Tint
        /// Whether a `bordered` layer's border runs round it. A selected pin's ring and teardrop have
        /// none, since theirs would fill the gap between them.
        var bordered = true
        /// How far, 0 to 1, a deep gel hides the little it lets through of what is behind it, such as another pin's number.
        var solid: CGFloat = 0
        /// How it melts into the shapes before it, in a gel whose shapes are one body, in the first one's colour.
        var melt: Melt?

        struct Melt: Equatable {
            /// How far the two surfaces reach for each other, pt.
            var neck: CGFloat = 0
            /// How far, 0 to 1, its highlight runs on along the sides that face away from the light.
            var lightRuns: CGFloat = 0
        }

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
