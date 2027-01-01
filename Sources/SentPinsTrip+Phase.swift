import QuartzCore

extension SentPinsTrip {
    /// Where the pins are on their way.
    enum Phase {
        /// The copies are drawn over the pins, all but clear, until the display has shown them.
        case ready
        case out
        /// The card draws the pins. The copies wait, all but clear, in case the send is taken back.
        case landed
        case back
        /// The copies fade: the card or the window they fly to is out of sight.
        case fading(from: CFTimeInterval, then: () -> Void)
        case over
    }
}
