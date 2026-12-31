import AppKit

extension DecisionRailView {
    /// How far to move a press at `point`, in the window, so it lands on what is drawn there while the rail moves. A press on
    /// nothing goes to the rail's edge, which takes none.
    func drift(at point: NSPoint) -> CGSize {
        let now = CACurrentMediaTime()
        guard let motion, motion.isMoving(at: now) else { return .zero }
        let drawn = places(motion.pose(at: now)), rest = places(motion.target), place = convert(point, from: nil)
        let on = zip(areas(drawn), areas(rest)).first { $0.0.contains(place) }
        guard let on else {
            let inRail = place.x >= Self.padding && place.x < Self.padding + Self.width
            return inRail ? CGSize(width: Self.padding + 2 - place.x, height: 0) : .zero
        }
        // The window's y goes up.
        return CGSize(width: 0, height: on.0.minY - on.1.minY)
    }

    /// The parts that take presses, where they show.
    private func areas(_ places: DecisionRailPlaces) -> [CGRect] {
        let pose = places.pose, side = Self.padding + Self.side, top = Self.padding + places.top
        let question = CGRect(x: side, y: top, width: Self.cardWidth, height: pose.shownQuestion)
        let under = pose.head - pose.scroll
        let options = CGRect(x: side, y: top + under + DecisionRailPlaces.listTop, width: Self.cardWidth, height: pose.options - DecisionRailPlaces.listTop)
        let foot = CGRect(x: side, y: top + under + pose.options, width: Self.cardWidth, height: pose.foot).intersection(question)
        let box = CGRect(x: side, y: top + pose.shownQuestion + Self.footTop, width: Self.cardWidth, height: Self.wordsTop + pose.words)
        let send = CGRect(x: side, y: box.maxY, width: Self.cardWidth, height: Self.sendRowHeight)
        return places.rows.map { row in
            CGRect(x: side, y: options.minY + row.top, width: Self.cardWidth, height: row.height).intersection(options).intersection(question)
        } + [foot, box, send]
    }

    /// The pointer moved to `point`, in the window, or left the rail.
    func point(at point: NSPoint?) {
        pointer = point
        let now = CACurrentMediaTime()
        var id: String?
        if let point, let motion {
            let place = convert(point, from: nil), rows = areas(places(motion.pose(at: now)))
            id = zip(cards, rows).first { $0.1.contains(place) }?.0.option.id
        }
        guard id != pointedAt else { return }
        pointedAt = id
        cards.forEach(show)
        actions.onPoint(id)
    }

    /// Once the rail is at rest, the words that waited for that change, and the pointer is on what came to rest under it.
    func lookAgainAtRest() {
        guard let motion, motion.isMoving(at: CACurrentMediaTime()) else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + motion.end - CACurrentMediaTime()) { [weak self] in
            guard let self, self.motion?.isMoving(at: CACurrentMediaTime()) == false else { return }
            cards.forEach(show)
            if pointer != nil { point(at: pointer) }
        }
    }
}
