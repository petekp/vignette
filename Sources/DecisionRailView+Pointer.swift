import AppKit

extension DecisionRailView {
    /// Where a press goes that comes while the rail moves.
    enum Press {
        case stays
        /// This far from where it is, to where the part drawn under it comes to rest.
        case moves(CGSize)
        /// It gives the message the keys and goes no further. AppKit follows a press on words by itself, so it would put
        /// the start where the words come to rest, the end where the pointer is, and select what is between.
        case onWords
    }

    private enum Part: Equatable {
        case option(String), foot, words, send
    }

    /// Where a press at `point`, in the window, goes so it lands on what is drawn there. A press on nothing goes to the
    /// rail's edge, which takes none.
    func press(at point: NSPoint) -> Press {
        let now = CACurrentMediaTime()
        guard let motion = scrolledMotion, motion.isMoving(at: now) else { return .stays }
        let place = convert(point, from: nil)
        let on = zip(areas(places(motion.pose(at: now))), areas(places(motion.target))).first { $0.0.place.contains(place) }
        guard let (drawn, rest) = on else {
            let inRail = place.x >= Self.padding && place.x < Self.padding + Self.width
            return inRail ? .moves(CGSize(width: Self.padding + 2 - place.x, height: 0)) : .stays
        }
        let drift = drawn.place.minY - rest.place.minY
        if drawn.part == .words { return abs(drift) < 1 ? .stays : .onWords }
        // The window's y goes up.
        return .moves(CGSize(width: 0, height: drift))
    }

    /// The parts that take presses, where they show.
    private func areas(_ places: DecisionRailPlaces) -> [(part: Part, place: CGRect)] {
        let pose = places.pose, side = Self.padding + Self.side, top = Self.padding + places.top
        let question = CGRect(x: side, y: top, width: Self.cardWidth, height: pose.shownQuestion)
        let under = pose.head - pose.scroll
        let options = CGRect(x: side, y: top + under + DecisionRailPlaces.listTop, width: Self.cardWidth, height: pose.options - DecisionRailPlaces.listTop)
        let foot = CGRect(x: side, y: top + under + pose.options, width: Self.cardWidth, height: pose.foot).intersection(question)
        let box = CGRect(x: side, y: top + pose.shownQuestion + Self.footTop, width: Self.cardWidth, height: Self.wordsTop + pose.words)
        let send = CGRect(x: side, y: box.maxY, width: Self.cardWidth, height: Self.sendRowHeight)
        let rows = zip(cards, places.rows).map { card, row in
            let place = CGRect(x: side, y: options.minY + row.top, width: Self.cardWidth, height: row.height)
            return (Part.option(card.option.id), place.intersection(options).intersection(question))
        }
        return rows + [(.foot, foot), (.words, box), (.send, send)]
    }

    /// The option at `place` with the rail in `pose`.
    private func option(at place: CGPoint, in pose: DecisionRailPose) -> String? {
        guard case .option(let id) = areas(places(pose)).first(where: { $0.place.contains(place) })?.part else { return nil }
        return id
    }

    /// The pointer moved to `point`, in the window, or left the rail.
    func point(at point: NSPoint?) {
        pointerCameIn = point != nil
        if let point, let motion = scrolledMotion {
            light(option(at: convert(point, from: nil), in: motion.pose(at: CACurrentMediaTime())))
        }
        lookAgain()
    }

    /// The rail moves, or was scrolled, under a pointer that stays. The option that comes to rest there is lit as soon as it is
    /// drawn there for good, and the ones that only pass by are not.
    func lookAgain() {
        looks += 1
        guard pointerCameIn, let point = pointer(), let motion = scrolledMotion else { return light(nil) }
        let look = looks, now = CACurrentMediaTime(), step = 1.0 / 120, place = convert(point, from: nil)
        let atRest = option(at: place, in: motion.target)
        let steps = Array(stride(from: now, to: max(now, motion.end), by: step))
        guard let lastWithout = steps.last(where: { option(at: place, in: motion.pose(at: $0)) != atRest }) else { return light(atRest) }
        DispatchQueue.main.asyncAfter(deadline: .now() + lastWithout + step - now) { [weak self] in
            guard let self, looks == look else { return }
            if pointer() == point { light(atRest) } else { lookAgain() }
        }
    }

    private func light(_ id: String?) {
        guard id != pointedAt else { return }
        pointedAt = id
        cards.forEach(show)
        actions.onPoint(id)
    }
}
