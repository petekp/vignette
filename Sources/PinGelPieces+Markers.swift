import QuartzCore

/// A gel whose markers change size together, as in a flight, draws each once in a piece of its own and scales the pieces.
/// They may overlap: each holds its own marker alone, and lies over those before it as it would in one picture.
extension PinGelPieces {
    /// The next `boxes` of a gel, after those that no marker has, and the point it is scaled about, in pt from the gel's corner.
    struct Marker {
        let boxes: Int
        let tip: CGPoint
    }

    /// Which of `all` boxes each marker has. Those before the first marker's belong to other layers.
    private func ranges(in all: Int) -> [Range<Int>] {
        var next = all - markers.reduce(0) { $0 + $1.boxes }
        return markers.map { marker in
            defer { next += marker.boxes }
            return next..<next + marker.boxes
        }
    }

    /// The markers' pieces in rows on one sheet, and the room they take. They are not cut at the picture's edge, since a cut
    /// would shrink away from it with its marker.
    func markerPieces(_ boxes: [Box]) -> (pieces: [Piece], size: CGSize) {
        let widest = Self.longestSide / 4
        var pieces: [Piece] = [], at = CGPoint.zero, row: CGFloat = 0, width: CGFloat = 0
        for (index, range) in ranges(in: boxes.count).enumerated() {
            let place = boxes[range].reduce(CGRect.null) { $0.union(Self.rect($1.outer).integral) }
            guard !place.isEmpty else { continue }
            if at.x > 0, at.x + place.width + 2 > widest { (at, row) = (CGPoint(x: 0, y: at.y + row), 0) }
            pieces.append(Piece(place: place, onSheet: CGPoint(x: at.x + 1, y: at.y + 1), stands: false, marker: index))
            at.x += place.width + 2
            (row, width) = (max(row, place.height + 2), max(width, at.x))
        }
        return (pieces, CGSize(width: width, height: at.y + row))
    }

    /// Marker `index`'s own boxes, and before them those under it, which its glass bends and does not draw.
    func boxes(seenBy index: Int, among boxes: [Box]) -> [Box] {
        let own = ranges(in: boxes.count)[index]
        return boxes[..<own.lowerBound].map { box in
            var under = box
            under.more.y = 1
            return under
        } + boxes[own]
    }

    func scaleMarkers(to size: CGFloat) {
        guard size != self.size else { return }
        self.size = size
        for (layer, piece) in zip(pieceLayers, pieces) {
            guard let marker = piece.marker else { continue }
            let place = piece.place
            show(layer, in: CGRect(x: place.minX / scale, y: place.minY / scale, width: place.width / scale, height: place.height / scale), of: markers[marker])
        }
    }

    func show(_ layer: CALayer, in frame: CGRect, of marker: Marker) {
        let tip = marker.tip
        layer.bounds = CGRect(origin: .zero, size: frame.size)
        layer.position = CGPoint(x: tip.x + (frame.minX - tip.x) * size, y: tip.y + (frame.minY - tip.y) * size)
        layer.setAffineTransform(CGAffineTransform(scaleX: size, y: size))
    }
}
