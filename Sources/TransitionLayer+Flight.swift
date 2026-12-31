import SwiftUI

extension TransitionLayer {
    struct Flight: Identifiable {
        let id: UUID
        var image: NSImage
        /// The drawing's marks over the image, or nil when it has none.
        var marks: MarkLayers?
        var frame: CGRect      // top-left origin, in the layer's own coordinates
        var look: Look
        /// The shape the picture is drawn in, width over height, filling the frame: the image's own,
        /// or no wider than the frame where the look fills its width. Animated with the frame.
        var aspect: CGFloat
        var opacity: Double = 1
        /// How far to the side of `frame` the picture is drawn, which moves on a spring of its own.
        var across: CGFloat = 0
        var acrossSpring: Animation?
        var caption: Caption?
        /// Leaving the annotator, which still draws the title in `caption`: the flight shows it from
        /// `annotatorStoppedDrawing`.
        var leavingAnnotator = false
        /// The path this flight is on, last, after those it was on since it last rested.
        private(set) var paths = [Path()]
        /// How much of each path's bow is drawn: all of it from the path the flight has settled on.
        private(set) var shares = BowShares(values: [1])
        /// Shift pushes it down as it leaves with the column, on top of its path. Nil on any other flight.
        var push: CardPress?
        var generation = 0
        /// Runs when `end(id:)` or `endAll()` removes this flight before it arrived, so whatever it
        /// was covering can take over. Aiming the flight again replaces it; arriving clears it.
        var dropped: (() -> Void)?

        /// Aims the flight down `path`, whose bow is not drawn until `bendAcross`. The old paths stay, except one
        /// from earlier in the same turn, which was never drawn.
        mutating func turn(onto path: Path) {
            if shares.values.last == 0 { paths.removeLast() } else { shares.values.append(0) }
            paths.append(path)
        }

        /// Gives the last path all of the bow. Animated, each path's share goes on from what it is and at the speed it has.
        mutating func bendAcross() {
            shares.values = paths.indices.map { $0 == paths.count - 1 ? 1 : 0 }
        }

        /// The flight has arrived, so its earlier paths no longer count.
        mutating func settleOnPath() {
            paths = paths.suffix(1)
            bendAcross()
        }
    }

    /// A rect that swallows every press for a while, whatever is under it.
    struct SwallowRect: Identifiable {
        let id = UUID()
        let rect: NSRect       // on screen
        let frame: CGRect      // top-left origin, in the layer's own coordinates
    }

    /// A larger decode of the flight's picture, or its first one, arrived in mid-flight.
    func setImage(id: UUID, _ image: NSImage) {
        guard let i = model.flights.firstIndex(where: { $0.id == id }) else { return }
        model.flights[i].image = image
        model.flights[i].marks?.takePicture(image.picture)
    }

    /// The annotator no longer draws the title of the image leaving it, so the flight taking that
    /// image home shows its caption from this commit on.
    func annotatorStoppedDrawing() {
        withTransaction(Transaction(animation: nil)) {
            for i in model.flights.indices where model.flights[i].leavingAnnotator { model.flights[i].leavingAnnotator = false }
        }
    }

    /// Whether `id` has a flight in the air or resting on its target.
    func isFlying(_ id: UUID) -> Bool {
        model.flights.contains { $0.id == id }
    }

    /// Whether any picture is in the air or resting on its target.
    var hasFlights: Bool { !model.flights.isEmpty }

    /// The cards that leave with the column, which Shift pushes with it.
    var pushed: Set<UUID> { Set(model.flights.filter { $0.push != nil }.map(\.id)) }

    func marks(of id: UUID) -> MarkLayers? {
        model.flights.first { $0.id == id }?.marks
    }

    func restyle(_ style: TextStyle, markStyle: MarkStyle) {
        for flight in model.flights { flight.marks?.restyle(style, markStyle: markStyle) }
    }

    /// The thing the flight stands in for is on screen now and draws the shadow itself. Called in
    /// the same run loop turn as that card or window appearing, so the shadow is never drawn twice
    /// (which darkens the edge for as long as the flight image stays) and never missing.
    func dropShadow(id: UUID) {
        guard let i = model.flights.firstIndex(where: { $0.id == id }) else { return }
        model.flights[i].look.shadowOpacity = 0
    }
}
