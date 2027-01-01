import CoreGraphics

extension LiveAnswerLayout {
    /// Where the comment field hangs from the pin on `mark`: beside its teardrop, right of it first. It
    /// keeps clear of every pin, of the pin's own area, and of the answers and cards in `scene.notes`. It
    /// may cover the window's text.
    static func fieldHang(_ size: CGSize, for mark: Mark, style: PinStyle, scene: Scene) -> PopoverPlace? {
        guard let pin = mark.livePin else { return noteHang(size, for: mark, scene: scene) }
        let sides = sides(of: pin.square(style))
        let spots = [PopoverPlace.Edge.right, .left, .above, .below].compactMap { edge in sides.first { $0.edge == edge } }
        let teardrops = (scene.ink + [mark]).compactMap { $0.livePin?.square(style) }
        let others = scene.ink.filter { $0.id != mark.id }.flatMap { strokes(of: $0, pad: 4) }
        let own = pin.area.map { [$0.insetBy(dx: -4, dy: -4)] } ?? []
        return hang(size, from: mark.id, spots: spots, scene: scene, marks: teardrops + others + own + scene.notes, text: []).place
    }

    /// Where the popover the person types their note in hangs from `mark`, as a hand writes a note:
    /// from an arrow's tail on the side away from its head, or off a loop's or a box's side, right of it
    /// first. `size` is its body at the height it may grow to. It is a window of its own, so it may
    /// leave the window for the rest of the screen. It keeps clear of the person's ink and notes,
    /// and covers the window's text beside the ink rather than go elsewhere: a note away from its ink
    /// reads as being about something else.
    static func noteHang(_ size: CGSize, for mark: Mark, scene: Scene) -> PopoverPlace? {
        let others = scene.ink.filter { $0.id != mark.id }
        let ink = LiveAnswerLayout.Scene(room: scene.room, ink: others, text: [])
        return hang(size, from: mark.id, spots: noteSpots(for: mark), scene: scene,
                    marks: others.flatMap { strokes(of: $0, pad: 4) } + scene.notes + strokes(of: mark, pad: 4),
                    text: scene.text.map { $0.insetBy(dx: -2, dy: -2) } + enclosed(in: ink)).place
    }

    /// Where a note's popover may hang from `mark`, most natural first.
    private static func noteSpots(for mark: Mark) -> [(at: CGRect, edge: PopoverPlace.Edge)] {
        guard case .arrow(let arrow) = mark.geometry else {
            let sides = sides(of: mark.shapeExtent ?? .null)
            return [PopoverPlace.Edge.right, .above, .left, .below].compactMap { edge in sides.first { $0.edge == edge } }
        }
        let away = leaving(arrow)
        let tail = CGRect(x: arrow.start.x - 0.5, y: arrow.start.y - 0.5, width: 1, height: 1)
        func facing(_ edge: PopoverPlace.Edge) -> CGFloat {
            switch edge {
            case .below: away.dy
            case .above: -away.dy
            case .right: away.dx
            case .left: -away.dx
            }
        }
        return PopoverPlace.Edge.allCases.sorted { facing($0) > facing($1) }.map { (tail, $0) }
    }
}
