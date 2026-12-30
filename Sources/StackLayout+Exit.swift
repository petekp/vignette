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

extension ThumbnailController {
    /// From the first card of the column starting to slide out to the last one having left.
    var slideOutSeconds: Double { ui.slideOutDuration + lastSlideDelay + 0.05 }

    /// From the column starting to slide out until its last card is past the screen's edge, shadow and pins included.
    var outOfSightSeconds: Double {
        let hangsOver = model.sentPins.isEmpty ? layout.cardShadowRoom : StackLayout.pinRoom
        let way = (layout.columnWidth + layout.margin + hangsOver) / layout.columnExitDistance
        // The slide starts with the next frame, which can be late.
        let start = 1.0 / 30
        return min(slideOutSeconds, lastSlideDelay + start + Anim.reaches(Double(way), spring: ui.slideOutDuration))
    }

    /// How long the last card of the column waits before it slides out.
    private var lastSlideDelay: Double { Double(max(0, model.cards.count - 1)) * StackView.staggerStep(count: model.cards.count) }
}
