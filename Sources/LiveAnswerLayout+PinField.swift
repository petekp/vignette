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
        return hang(size, from: nil, spots: spots, scene: scene, marks: teardrops + others + own + scene.notes, text: []).place
    }
}
