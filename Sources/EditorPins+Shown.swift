import AppKit

extension EditorPins {
    struct Shown: Equatable {
        let placement: PinPlacement
        /// The pins whose area's outline shows, and those whose gel keeps drifting, as an open pin's does.
        let outlined: [Pin]
        let drifting: Set<Pin.ID>
        let selected: Set<Pin.ID>
        let handles: EditorCore.PinCorners?
        let markStyle: MarkStyle
        let transform: CGAffineTransform
        /// The pins whose hover card covers their teardrop and draws it itself, which the editor leaves out.
        var covered: Set<Pin.ID> = []
        /// The teardrop a box just drawn offers to become a comment with.
        var offer: EditorCore.CommentOffer?
        /// The share of its size each pin has, out of its tip, and of its width its outline has, on top of a bloom's.
        var size: CGFloat = 1

        /// Whether the picture moved since `earlier`, as in a zoom's step, or a pin both show is in another
        /// place, as in a drag or a nudge.
        func moved(since earlier: Shown) -> Bool {
            guard transform == earlier.transform else { return true }
            let tips = Dictionary(earlier.placement.drops.map { ($0.id, $0.tip) }) { first, _ in first }
            var places = Dictionary(earlier.outlined.map { ($0.id, $0.place) }) { first, _ in first }
            if let pin = earlier.handles?.pin { places[pin.id] = pin.place }
            let areas = outlined + (handles.map { [$0.pin] } ?? [])
            return placement.drops.contains { drop in tips[drop.id].map { $0 != drop.tip } ?? false }
                || areas.contains { pin in places[pin.id].map { $0 != pin.place } ?? false }
        }
    }
}
