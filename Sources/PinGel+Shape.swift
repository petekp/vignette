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
        /// The corner that comes to a point, as a teardrop's tip does, and how round it is all the same.
        var sharp: Corner?
        var sharpRadius: CGFloat = 0
        /// How round every corner of a body with no `sharp` one looks, when that is less than `radius`, which its light goes by.
        var rounding: CGFloat?
        /// The rod's width along the box's edge, or nil for the box itself.
        var rod: CGFloat?
        var tint: Tint
        /// How it melts into the shapes before it, in a gel whose shapes are one body, in the first one's colour.
        var melt: Melt?
        var light = Light()
        /// How high it is over what it lies on (`PinHeight`).
        var height: CGFloat = 0
        /// Whether it is one flat colour that gives off no light, as a selected pin's ring is.
        var isPlain = false
        /// Whether another layer draws it under this one, whose glass shows it bent and does not draw it.
        var isBeneath = false
        /// A pin on its way, which `rect` holds the round head of, and `sharp` says nothing about.
        var drop: Drop?

        /// What a pin says by its light, each 0 to 1 but the first.
        struct Light: Equatable {
            /// How much light it gives off, 1 at rest.
            var glow: CGFloat = 1
            /// How full of light the glass is.
            var full: CGFloat = 0
            /// How far its light has gone out and its rim is dark.
            var out: CGFloat = 0
            /// How far its rim waits for the light that goes round it (`LivePinLight`).
            var works: CGFloat = 0

            /// The light of an area's outline that is `lit` up, 0 at rest to 1 selected.
            static func outline(lit: CGFloat) -> Light { Light(glow: 1 + 0.15 * lit, full: lit) }
        }

        struct Drop: Equatable {
            /// From the middle of the head to the middle of its tail's end, which is `sharpRadius` round.
            var tail: CGVector
            var stretch = PinStretch()
        }

        struct Melt: Equatable {
            /// How far the two surfaces reach for each other, pt.
            var neck: CGFloat = 0
        }

        /// How far from the middle of its head a drop may reach, in the head's own radius. Fixed, so a drop that stretches keeps
        /// the size of its picture.
        private static let dropReach: CGFloat = 2.2

        /// The box it fills, without its light.
        var filled: CGRect {
            guard drop != nil else { return rect }
            let past = rect.width / 2 * (Self.dropReach - 1)
            return rect.insetBy(dx: -past, dy: -past)
        }

        /// The box it fills as it is stretched now, without its light.
        var filledNow: CGRect {
            guard let drop else { return rect }
            let half = rect.width / 2, wide = half * drop.stretch.longer(along: CGVector(dx: 1, dy: 0)), high = half * drop.stretch.longer(along: CGVector(dx: 0, dy: 1))
            let end = CGRect(x: rect.midX + drop.tail.dx, y: rect.midY + drop.tail.dy, width: 0, height: 0).insetBy(dx: -sharpRadius, dy: -sharpRadius)
            return rect.insetBy(dx: half - wide, dy: half - high).union(end)
        }

        static func body(of teardrop: PinTeardrop, tint: Tint, height: CGFloat) -> Shape {
            let square = teardrop.square, radius = min(square.width, square.height) / 2
            let tip = Corner(right: teardrop.tip.x > square.midX, bottom: teardrop.tip.y > square.midY)
            return Shape(rect: square, radius: radius, sharp: tip, sharpRadius: Self.tip(of: radius), tint: tint, height: height)
        }

        /// How round the tip of a teardrop `radius` round is: `GelLook.tip`, or less on a smaller one, as on a pin that blooms.
        static func tip(of radius: CGFloat) -> CGFloat { min(GelLook.tip, radius * 0.12) }

        /// A rod `width` wide centred on `rect`'s edge, its corners `corner` round or half its width, whichever is rounder.
        static func outline(_ rect: CGRect, width: CGFloat, corner: CGFloat, tint: Tint, height: CGFloat) -> Shape {
            Shape(rect: rect, radius: max(corner, width / 2), rod: width, tint: tint, height: height)
        }

        /// The square on an area's `corner`, and the white one in its middle, at `share` of their size.
        static func handle(at corner: CGPoint, share: CGFloat, glow: CGFloat = 1, style: PinStyle, tint: Tint, lift: CGFloat) -> Shape {
            let square = square(at: corner, side: style.gelHandle * share)
            return Shape(rect: square, radius: square.width / 2, rounding: square.width * handleRounding(style), tint: tint, light: Light(glow: glow * share),
                         height: PinHeight.handle(style.elevation) + lift)
        }

        static func handleCore(at corner: CGPoint, share: CGFloat, style: PinStyle) -> Shape {
            let square = square(at: corner, side: style.gelHandleCore * share)
            return Shape(rect: square, radius: square.width / 2, rounding: square.width * handleRounding(style), tint: Tint(color: style.gelHandleCoreColor, ground: 0),
                         isPlain: true)
        }

        private static func square(at middle: CGPoint, side: CGFloat) -> CGRect {
            CGRect(x: middle.x - side / 2, y: middle.y - side / 2, width: side, height: side)
        }

        private static func handleRounding(_ style: PinStyle) -> CGFloat { min(max(style.gelHandleRounding, 0), 0.5) }

        var beneath: Shape {
            var under = self
            under.isBeneath = true
            return under
        }

        func offsetBy(dx: CGFloat, dy: CGFloat) -> Shape {
            var moved = self
            moved.rect = rect.offsetBy(dx: dx, dy: dy)
            return moved
        }
    }
}
