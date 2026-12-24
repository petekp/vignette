import AppKit

/// A person's comment pinned to the live screen: its number, and the point or the area it is on, in the
/// coordinates of the mark that carries it (`Mark.livePin`). The pin a saved drawing holds is `Pin`.
struct LivePin: Equatable {
    /// From 1, in the order the pins were placed.
    var number: Int
    private(set) var place: Pin.Place
    /// Which way the teardrop faces, turned once from the edges of the screen it was placed on, so that a
    /// window dragged past an edge does not flip it.
    let orientation: PinTeardrop.Orientation
    /// The comment, from the moment the pin is sent. Until then `LivePins` holds the words being typed.
    var words = ""

    /// A pin at `place` on `screen`, both in the same coordinates.
    init(number: Int, at place: Pin.Place, on screen: CGRect, markStyle: MarkStyle) {
        self.number = number
        self.place = place
        let pin = Pin(id: UUID(), number: number, place: place, comments: [])
        orientation = PinTeardrop.facing(tip: CGPoint(x: pin.tip.x - screen.minX, y: pin.tip.y - screen.minY), side: markStyle.pin.side,
                                         edge: markStyle.edgeWidth, in: PixelSize(width: Int(screen.width), height: Int(screen.height)),
                                         area: pin.area?.offsetBy(dx: -screen.minX, dy: -screen.minY), leftward: pin.leansLeft)
    }

    var tip: CGPoint {
        switch place {
        case .point(let point): point
        case .area(let frame, let corner): corner.point(of: frame)
        }
    }

    var area: CGRect? {
        if case .area(let frame, _) = place { return frame }
        return nil
    }

    func moved(by offset: CGVector) -> LivePin {
        var moved = self
        switch place {
        case .point(let point): moved.place = .point(point.moved(by: offset))
        case .area(let frame, let tip): moved.place = .area(frame.offsetBy(dx: offset.dx, dy: offset.dy), tip: tip)
        }
        return moved
    }

    func teardrop(_ style: PinStyle) -> PinTeardrop {
        PinTeardrop(number: number, agent: false, tip: tip, orientation: orientation, side: style.side, style: style)
    }

    /// The square the teardrop covers.
    func square(_ style: PinStyle) -> CGRect { PinTeardrop.square(tip: tip, orientation: orientation, side: style.side) }

    /// The rect the teardrop and the area cover, without their light.
    func frame(_ style: PinStyle) -> CGRect {
        let square = square(style)
        return area.map(square.union) ?? square
    }

    /// The pin as `EditorPins` places it.
    func placement(id: Pin.ID, _ style: PinStyle) -> PinPlacement {
        PinPlacement(side: style.side, drops: [PinPlacement.Drop(id: id, number: number, maker: .person, resolved: false, answeringAgent: nil,
                                                                        tip: tip, orientation: orientation, square: square(style), area: area)])
    }
}

extension Mark {
    /// The part of the screen the mark is about, in its own coordinates: a point pin's is the square
    /// reaching `reach` round its tip, and any other mark's is its shape.
    func askedExtent(reach: CGFloat = 1) -> CGRect? {
        guard let pin = livePin, pin.area == nil else { return shapeExtent }
        return CGRect(x: pin.tip.x - reach, y: pin.tip.y - reach, width: reach * 2, height: reach * 2)
    }

    /// The mark that carries `pin`: a rectangle over its area, or over a point pin's teardrop.
    init(id: UUID = UUID(), _ pin: LivePin, markStyle: MarkStyle) {
        self.init(id: id, geometry: .rectangle(pin.area ?? pin.frame(markStyle.pin)))
        livePin = pin
    }
}
