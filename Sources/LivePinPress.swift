import CoreGraphics

/// One press of the pointer while live ink holds its keys: a click, which drops a point pin, until it has
/// gone as far as a drag, and from then on the area between the press and the pointer, by the rules of
/// the editor's Comment tool (`EditorCore.placeArea`).
struct LivePinPress: Equatable {
    let start: CGPoint
    private(set) var pointer: CGPoint
    /// The corner of the area the pointer is at, from the moment the press is a drag.
    private var corner: Pin.Corner?

    init(at start: CGPoint) {
        self.start = start
        pointer = start
    }

    var isDrag: Bool { corner != nil }

    mutating func move(to point: CGPoint, dragDistance: CGFloat) {
        pointer = point
        guard isDrag || hypot(point.x - start.x, point.y - start.y) > dragDistance else { return }
        let held = corner ?? Pin.Corner(from: start, to: point)
        corner = Pin.Corner(from: start, to: point, holding: held, within: dragDistance)
    }

    /// The least of a drag's area that is drawn, so it stays in sight as the pointer crosses the row or the column it was pressed in.
    private static let thinnest: CGFloat = 1

    /// Where the pin is while the button is down: nil for a click.
    var area: Pin.Place? {
        guard let corner else { return nil }
        return .area(CGRect(x: min(start.x, pointer.x), y: min(start.y, pointer.y),
                            width: max(abs(pointer.x - start.x), Self.thinnest), height: max(abs(pointer.y - start.y), Self.thinnest)), tip: corner)
    }

    /// Where the pin is once the button is up: an area under `smallest` on its short side is a point.
    func placed(smallest: CGFloat) -> Pin.Place {
        guard let area, min(abs(pointer.x - start.x), abs(pointer.y - start.y)) >= smallest else { return .point(start) }
        return area
    }
}
