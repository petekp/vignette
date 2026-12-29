import QuartzCore

/// The pins going from the editor to a flight, from one flight to another, and from a flight to the editor.
extension EditorPins {
    /// Goes on from the edges and the heights `other` shows, so the same pins look the same as they change hands.
    func goOn(from other: EditorPins) {
        backdrop = other.backdrop
        shownTints = other.shownTints
        takeEdges(of: other)
        raises.goOn(from: other.raises)
        holds.goOn(from: other.holds)
        if let offer = other.offerGrowth {
            let share = Tween(initial: offer.share.value, ticks: .inkClock) { [weak self] _ in self?.stepped() }
            offerGrowth = (offer.box, share, offer.toward)
            share.animate(to: offer.toward, duration: Settings.shared.motionUI.pinBloomDuration)
        }
    }

    /// Goes on with the fades of `other`'s edges.
    func takeEdges(of other: EditorPins) {
        edges.goOn(from: other.edges)
        drawStep()
    }
}
