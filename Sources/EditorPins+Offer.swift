import QuartzCore

extension EditorPins {
    /// The offer blooms in as a new pin does, to `PinStyle.offerSize` of a pin's size, grows to a whole
    /// pin under the pointer and back when it leaves, on the bloom's spring.
    func growOffer(_ offer: EditorCore.CommentOffer?, style: PinStyle) {
        guard let offer else {
            offerGrowth?.share.stop()
            offerGrowth = nil
            return
        }
        let ui = Settings.shared.motionUI
        let toward = offer.hovered ? 1 : min(max(style.offerSize, 0), 1)
        if let growth = offerGrowth, growth.box == offer.box {
            guard growth.toward != toward else { return }
            offerGrowth?.toward = toward
            growth.share.animate(to: toward, duration: ui.pinBloomDuration)
            return
        }
        offerGrowth?.share.stop()
        let share = Tween(initial: toward * CGFloat(min(max(ui.pinBloomFrom, 0), 1)), ticks: .inkClock) { [weak self] _ in self?.stepped() }
        offerGrowth = (offer.box, share, toward)
        share.animate(to: toward, duration: ui.pinBloomDuration)
    }
}
