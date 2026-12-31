import AppKit

extension EditorView {
    static func cursor(_ cursor: EditorCore.Cursor) -> NSCursor {
        switch cursor {
        case .arrow: return .arrow
        case .crosshair: return .crosshair
        case .iBeam: return .iBeam
        case .openHand: return .openHand
        case .closedHand: return .closedHand
        case .comment(let color): return commentCursor(color)
        case .resize(let position):
            if #available(macOS 15.0, *) {
                let frame: NSCursor.FrameResizePosition
                switch position {
                case .topLeft: frame = .topLeft
                case .topRight: frame = .topRight
                case .bottomLeft: frame = .bottomLeft
                case .bottomRight: frame = .bottomRight
                case .top: frame = .top
                case .bottom: frame = .bottom
                case .left: frame = .left
                case .right: frame = .right
                }
                return .frameResize(position: frame, directions: .all)
            }
            // macOS 14 has no public diagonal resize cursor.
            switch position {
            case .left, .right: return .resizeLeftRight
            case .top, .bottom: return .resizeUpDown
            case .topLeft, .topRight, .bottomLeft, .bottomRight: return .crosshair
            }
        }
    }

    private static var commentCursors: [String: NSCursor] = [:]

    /// The crosshair with its hot spot at the cross, and up and to its right a small marker, so
    /// the pointer says a click places a pin. `share` is how much of its size the marker has.
    static func commentCursor(_ color: SRGB, share: CGFloat = 1) -> NSCursor {
        let steps = PinPointerMarker.side * 2, share = (share * steps).rounded() / steps, name = "\(color.hex) \(share)"
        if let cursor = commentCursors[name] { return cursor }
        let spot = CGPoint(x: 8, y: 16)
        let image = NSImage(size: NSSize(width: 24, height: 24), flipped: true) { _ in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            let cross = CGMutablePath()
            cross.move(to: CGPoint(x: spot.x - 7, y: spot.y)); cross.addLine(to: CGPoint(x: spot.x + 7, y: spot.y))
            cross.move(to: CGPoint(x: spot.x, y: spot.y - 7)); cross.addLine(to: CGPoint(x: spot.x, y: spot.y + 7))
            for (width, gray) in [(CGFloat(3), CGFloat(1)), (1, 0)] {
                ctx.addPath(cross)
                ctx.setLineWidth(width)
                ctx.setStrokeColor(gray: gray, alpha: 1)
                ctx.strokePath()
            }
            guard share > 0 else { return true }
            let tip = CGPoint(x: spot.x + PinPointerMarker.toTip.dx, y: spot.y + PinPointerMarker.toTip.dy)
            ctx.translateBy(x: tip.x, y: tip.y)
            ctx.scaleBy(x: share, y: share)
            PinPointerMarker.draw(in: ctx, tip: .zero, color: color)
            return true
        }
        let cursor = NSCursor(image: image, hotSpot: NSPoint(x: spot.x, y: spot.y))
        commentCursors[name] = cursor
        return cursor
    }
}
