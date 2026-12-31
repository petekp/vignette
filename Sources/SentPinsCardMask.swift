import AppKit
import QuartzCore

/// Hides what is behind a card: it covers all round the card but the card itself. The card stands still in it, so a card that
/// moves only moves the layer.
@MainActor
final class SentPinsCardMask {
    struct Card: Equatable {
        /// Where it is drawn, in global top-left points.
        var frame: CGRect
        var corner: CGFloat

        @MainActor init(tip: CGPoint, size: CGSize) {
            frame = CGRect(origin: CGPoint(x: tip.x - SentPinsCornerView.tip.x, y: tip.y - SentPinsCornerView.tip.y), size: size)
            corner = Settings.shared.data.ui.cardCornerRadius
        }

        /// Whether any of `pins` is near enough to be behind it. The mask's own edge would cut one farther off.
        @MainActor func isNear(_ pins: [PinGel.Shape]) -> Bool {
            let near = frame.insetBy(dx: -SentPinsCardMask.reaches / 2, dy: -SentPinsCardMask.reaches / 2)
            return pins.contains { $0.filled.intersects(near) }
        }
    }

    /// A card that slides away, a refresh ahead of where it was read: the display shows the mask, in a window of its own, that much later.
    struct Leaving {
        private var last: CGPoint?
        private var step = CGVector.zero
        private var readAt: CFTimeInterval = 0

        mutating func ahead(_ tip: CGPoint?, at now: CFTimeInterval) -> CGPoint? {
            guard let tip else { return nil }
            if now != readAt {
                if let last { step = CGVector(dx: tip.x - last.x, dy: tip.y - last.y) }
                last = tip
                readAt = now
            }
            return CGPoint(x: tip.x + step.dx, y: tip.y + step.dy)
        }
    }

    /// How far round the card it reaches, more than a pin with its tail and its light does.
    static let reaches: CGFloat = 160

    private let layer = CAShapeLayer()
    private var drawn: Card?

    init() {
        layer.anchorPoint = .zero
        layer.fillRule = .evenOdd
        layer.actions = ["position": NSNull(), "path": NSNull(), "contentsScale": NSNull()]
    }

    func beside(_ card: Card, scale: CGFloat) -> CALayer {
        let size = card.frame.size
        if drawn?.frame.size != size || drawn?.corner != card.corner {
            let hole = CGRect(origin: .zero, size: size), path = CGMutablePath()
            path.addRect(hole.insetBy(dx: -Self.reaches, dy: -Self.reaches))
            path.addPath(CGPath(roundedRect: hole, cornerWidth: min(card.corner, size.width / 2), cornerHeight: min(card.corner, size.height / 2), transform: nil))
            layer.path = path
            layer.contentsScale = scale
        }
        drawn = card
        layer.position = card.frame.origin
        return layer
    }
}
