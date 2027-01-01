import AppKit

extension EditorPins {
    struct Shown: Equatable {
        let placement: PinPlacement
        /// The pins whose area's outline shows.
        let outlined: [Pin]
        let selected: Set<Pin.ID>
        /// The area pins whose corners have handles.
        let handles: [EditorCore.PinCorners]
        let markStyle: MarkStyle
        let transform: CGAffineTransform
        /// The teardrop a box just drawn offers to become a comment with.
        var offer: EditorCore.CommentOffer?
        /// The share of its size each pin has, out of its tip, and of its width its outline has, on top of a bloom's.
        var size: CGFloat = 1
        /// The pins that give off more light: those hovered, selected, being placed or open.
        var raised: Set<Pin.ID> = []
        /// The pins a hand is moving.
        var held: Set<Pin.ID> = []
        /// How far the teardrops' light has gone out.
        var out: CGFloat = 0
        /// The share of their size the corner handles have.
        var handleSize: CGFloat = 1
        /// Whether the corner under the teardrop's tip has one too.
        var tipHasHandle = false
        var handleGlow: CGFloat = 1
        /// How far the areas' outlines are lifted over their height at rest, and lit up, 0 to 1.
        var lift: CGFloat = 0, lit: CGFloat = 0

        /// A selected pin has a ring, unless its box's corner handles already say it is selected.
        func showsRing(round id: Pin.ID) -> Bool { selected.contains(id) && !handles.contains { $0.pin.id == id } }

        /// Whether this has the same pins selected, outlined and in front as `other`.
        func looksSelected(as other: Shown) -> Bool {
            selected == other.selected && outlined.map(\.id) == other.outlined.map(\.id) && handles.map(\.pin.id) == other.handles.map(\.pin.id)
                && placement.front == other.placement.front
        }

        /// Whether the picture moved since `earlier`, as in a zoom's step, or a pin both show is in another
        /// place, as in a drag or a nudge.
        func moved(since earlier: Shown) -> Bool {
            guard transform == earlier.transform else { return true }
            let tips = Dictionary(earlier.placement.drops.map { ($0.id, $0.tip) }) { first, _ in first }
            var places = Dictionary(earlier.outlined.map { ($0.id, $0.place) }) { first, _ in first }
            for pin in earlier.handles.map(\.pin) { places[pin.id] = pin.place }
            let areas = outlined + handles.map(\.pin)
            return placement.drops.contains { drop in tips[drop.id].map { $0 != drop.tip } ?? false }
                || areas.contains { pin in places[pin.id].map { $0 != pin.place } ?? false }
        }
    }

    /// Makes one picture of those the pins' next steps draw into, so the first of a run makes none.
    func makeSpare() { _ = areaGel.makeSpare() || gel.makeSpare() || light?.makeSpare() == true }

    /// Draws the glass once without showing it or waiting (`PinWarmth`).
    func drawUnseen() {
        let gels = [areaGel, gel].filter(\.hasShapes)
        guard !gels.isEmpty, let commands = InkGel.metal?.queue.makeCommandBuffer() else { return }
        gels.forEach { $0.warm(into: commands) }
        commands.commit()
    }

    /// Lets the glass and what it bends go, until the next `show`.
    func clear() {
        behind.show(nil, pixels: .zero)
        for gel in [areaGel, gel] { gel.show([], moving: false) }
        shown = nil
        warmth.isOnPin = false
    }

    /// Fades what pin `id`'s teardrop wears from how it looks now to how this turn leaves it.
    func fadeFace(of id: Pin.ID, over seconds: CFTimeInterval) {
        guard seconds > 0, let face = drops[id] else { return }
        let fade = CATransition()
        fade.type = .fade
        fade.duration = seconds
        face.root.add(fade, forKey: "face")
    }
}
