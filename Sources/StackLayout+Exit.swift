import CoreGraphics

extension StackLayout {
    var columnExitDistance: CGFloat { offscreenDistance(cardWidth: columnWidth) }

    var stripExitDistance: CGFloat {
        offscreenDistance(cardWidth: columnWidth + stripGap + stripWidth + stripReveal(rows: StackLayout.stripRows))
    }

    func offscreen(_ slot: CGRect) -> CGRect {
        slot.offsetBy(dx: offscreenDistance(cardWidth: slot.width), dy: 0)
    }

    /// How far the column can move away from the screen's edge before the panel cuts off the
    /// widest card's shadow: the inset, less the shadow's blur, which spreads about twice its radius.
    var pullRoom: CGFloat { max(0, inset - ui.cardShadowRadius * 2) }
}
