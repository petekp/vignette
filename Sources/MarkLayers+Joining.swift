import QuartzCore

/// The flat markers that the editor shows joined with others. In a flight they move into the joined marker's outline while
/// they still hide it, so no edge of it shows through them. Their numbers and outlines go on the way, before the joined label shows.
extension MarkLayers {
    /// A flat marker that stands for other pins than the glass over its place does.
    struct Joining {
        let flat: PinLayer
        /// What it becomes at the editor's end, and what it became in the flight that this one turned round.
        let after: Change, before: Change

        enum Change {
            case none
            /// Its pins go into a joined marker, `along` of the way from its left end to its right.
            case joins(PinPlacement.Cluster, along: CGFloat)
            /// The editor has its pins in more than one marker, as with one of them open.
            case parts

            var isNone: Bool { if case .none = self { true } else { false } }
        }
    }

    /// Finds the flat markers that change in `placement`, or did in `before`.
    func findJoining(in placement: PinPlacement, before: PinPlacement?) {
        func change(of pins: [Pin.ID], in placement: PinPlacement?) -> Joining.Change {
            guard let placement else { return .none }
            guard let marker = placement.clusters.first(where: { $0.pins.contains(pins[0]) }) else { return pins.count > 1 ? .parts : .none }
            guard marker.pins != pins else { return .none }
            guard let first = marker.pins.firstIndex(of: pins[0]), marker.pins.count > pins.count, Set(marker.pins).isSuperset(of: pins) else { return .parts }
            return .joins(marker, along: min(CGFloat(first) / CGFloat(marker.pins.count - pins.count), 1))
        }
        for marker in joining {
            marker.flat.shift = .zero
            marker.flat.showNumber(1)
            marker.flat.rim.opacity = 1
        }
        joining = flatMarkers.compactMap { pins, flat in
            let joining = Joining(flat: flat, after: change(of: pins, in: placement), before: change(of: pins, in: before))
            return joining.after.isNone && joining.before.isNone ? nil : joining
        }
    }

    /// How much of the way into the joined marker a flat one is when the flight is `share` of the way to the editor.
    static func joined(_ share: CGFloat) -> CGFloat {
        let part = min(max(share / 0.3, 0), 1)
        return part * part * (3 - 2 * part)
    }

    /// Moves the flat markers as the flight goes. A joined marker is `size` times as large as at the editor's end.
    func join(share: CGFloat, size: CGFloat) {
        let joined = Self.joined(share), before = glassLeaving?.share.value ?? 0
        for marker in joining {
            var shift = CGVector.zero, own: CGFloat = 1
            for (change, part) in [(marker.after, 1 - before), (marker.before, before)] where part > 0 && !change.isNone {
                let way = marker.flat.way(to: change, size: size)
                shift = CGVector(dx: shift.dx + way.dx * joined * part, dy: shift.dy + way.dy * joined * part)
                own -= joined * part
            }
            marker.flat.shift = shift
            marker.flat.showNumber(own)
            marker.flat.rim.opacity = Float(own)
        }
    }
}

private extension PinLayer {
    /// What takes this marker, as it has grown, into its place in a joined one shown `size` times its size.
    func way(to change: MarkLayers.Joining.Change, size: CGFloat) -> CGVector {
        guard case .joins(let joined, let along) = change else { return .zero }
        func scaled(_ rect: CGRect, about tip: CGPoint, by scale: CGFloat) -> CGRect {
            CGRect(x: tip.x + (rect.minX - tip.x) * scale, y: tip.y + (rect.minY - tip.y) * scale, width: rect.width * scale, height: rect.height * scale)
        }
        let own = scaled(square, about: tip, by: growth), marker = scaled(joined.frame, about: joined.tip, by: size)
        return CGVector(dx: marker.minX + (marker.width - own.width) * along - own.minX, dy: marker.midY - own.midY)
    }
}
