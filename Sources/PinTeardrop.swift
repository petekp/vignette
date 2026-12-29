import AppKit
import QuartzCore

/// How a pin is drawn: a teardrop, a circle `PinStyle.side` pt across with the quarter toward its tip squared off
/// into a point. The tip is the corner of the square the circle fits in, and the pin's number sits in
/// the middle of the round part, the body. The renderer draws it (`Pin.draw`) and `PinLayer` shows the
/// same paths, so a pin looks the same in the editor, on a card, in flight and in a PNG.
///
/// A file stores a pin's place and never how it is drawn, so the orientation is worked out each time,
/// from the picture's edges at the drawing's own size, which every drawer shares.
struct PinTeardrop: Equatable {
    /// Where the body sits from the tip.
    enum Orientation: Equatable {
        /// Above the tip and to its right, so the tip is the body's bottom-left corner. The usual one:
        /// an area pin's body then sits outside the area, covering nothing it holds.
        case upRight
        case upLeft, downRight, downLeft
    }

    let orientation: Orientation
    /// The square the teardrop fits in, in px. A cluster's is as wide as its capsule.
    private(set) var square: CGRect
    /// What it wears in its middle, or nothing.
    private let label: String
    private let agent: Bool, isCluster: Bool
    private let style: PinStyle

    init(_ pin: Pin, in pixels: PixelSize, pointScale: CGFloat, markStyle: MarkStyle, pieceNumbers: [CGRect] = []) {
        let side = markStyle.pin.side * pointScale
        let orientation = Self.facing(tip: pin.tip, side: side, edge: markStyle.edgeWidth * pointScale, in: pixels, avoiding: pieceNumbers,
                                      area: pin.area, leftward: pin.leansLeft)
        self.init(number: pin.number, agent: pin.color == .agent, tip: pin.tip, orientation: orientation, side: side, style: markStyle.pin)
    }

    /// A teardrop `side` px across whose tip is at `tip`, wearing `number`, or no number for 0.
    init(number: Int, agent: Bool, tip: CGPoint, orientation: Orientation, side: CGFloat, style: PinStyle) {
        self.orientation = orientation
        self.agent = agent
        self.style = style
        square = Self.square(tip: tip, orientation: orientation, side: side)
        label = number > 0 ? "\(number)" : ""
        isCluster = false
    }

    /// A cluster: a teardrop widened into a capsule that fills `frame`, its tip at the corner of
    /// `frame` the orientation points from, wearing `label`.
    init(label: String, agent: Bool, orientation: Orientation, frame: CGRect, style: PinStyle) {
        self.orientation = orientation
        self.label = label
        self.agent = agent
        self.style = style
        square = frame
        isCluster = true
    }

    /// The teardrop's outline, in px.
    var body: CGPath {
        let corner = CGPath(rect: Self.corner(tip: tip, orientation: orientation, side: square.height), transform: nil)
        guard isCluster else { return CGPath(ellipseIn: square, transform: nil).union(corner) }
        let round = square.height / 2
        return CGPath(roundedRect: square, cornerWidth: round, cornerHeight: round, transform: nil).union(corner)
    }

    /// The number's letters, as outlines in px.
    var number: CGPath {
        guard !label.isEmpty else { return CGMutablePath() }
        let side = square.height, room = side * style.numberWidth
        return Self.letters(label, centredIn: square, size: side * style.numberSize, widest: isCluster ? square.width - room / 2 : room, agent: agent,
                            weight: style.numberWeight)
    }

    /// The same teardrop with its square's corner at zero, its size to a thousandth: a zoom keeps a pin's size but for what
    /// rounding does to it.
    var atOrigin: PinTeardrop {
        var moved = self
        moved.square = CGRect(x: 0, y: 0, width: (square.width * 1000).rounded() / 1000, height: (square.height * 1000).rounded() / 1000)
        return moved
    }

    /// All that the paths of a teardrop at the origin depend on.
    struct Outline: Hashable {
        let label: String, agent: Bool, isCluster: Bool, orientation: Orientation
        let width: CGFloat, height: CGFloat
        let numberSize: CGFloat, numberWidth: CGFloat, numberWeight: CGFloat
    }

    var outline: Outline {
        Outline(label: label, agent: agent, isCluster: isCluster, orientation: orientation, width: square.width, height: square.height,
                numberSize: style.numberSize, numberWidth: style.numberWidth, numberWeight: style.numberWeight)
    }

    private static func corner(tip: CGPoint, orientation: Orientation, side: CGFloat) -> CGRect {
        let right = orientation == .upRight || orientation == .downRight
        let up = orientation == .upRight || orientation == .upLeft
        return CGRect(x: right ? tip.x : tip.x - side / 2, y: up ? tip.y - side / 2 : tip.y, width: side / 2, height: side / 2)
    }

    var tip: CGPoint {
        CGPoint(x: orientation == .upRight || orientation == .downRight ? square.minX : square.maxX,
                y: orientation == .upRight || orientation == .upLeft ? square.maxY : square.minY)
    }

    static func square(tip: CGPoint, orientation: Orientation, side: CGFloat) -> CGRect {
        let right = orientation == .upRight || orientation == .downRight
        let up = orientation == .upRight || orientation == .upLeft
        return CGRect(x: right ? tip.x : tip.x - side, y: up ? tip.y - side : tip.y, width: side, height: side)
    }

    /// The orientation of a teardrop `side` px across, inside an edge `edge` px wide, whose tip is at
    /// `tip`: up and right, or up and left when `leftward`, unless that crosses the picture's top edge,
    /// when the body goes below the tip, or its side edge, when the body goes to the other side. A body that would then cover one of
    /// `avoiding`, or lie over `area` past its rim, turns to the first other orientation that does neither and stays inside the
    /// picture: flipped up or down, then left or right, then both. When none does, the edges decide.
    static func facing(tip: CGPoint, side: CGFloat, edge: CGFloat, in pixels: PixelSize, avoiding: [CGRect] = [],
                       area: CGRect? = nil, leftward: Bool = false) -> Orientation {
        let reach = side + edge
        let up = tip.y - reach >= 0, right = leftward ? tip.x - reach < 0 : tip.x + reach <= CGFloat(pixels.width)
        let byEdges = orientation(up: up, right: right)
        func covers(_ orientation: Orientation) -> Bool {
            let body = square(tip: tip, orientation: orientation, side: side)
            let overArea = area.map { body.intersects($0.insetBy(dx: 1, dy: 1)) } ?? false
            return overArea || avoiding.contains { $0.intersects(body.insetBy(dx: -edge, dy: -edge)) }
        }
        guard covers(byEdges) else { return byEdges }
        func fits(_ orientation: Orientation) -> Bool {
            let body = square(tip: tip, orientation: orientation, side: side)
            let x = body.minX < tip.x ? body.minX - edge >= 0 : body.maxX + edge <= CGFloat(pixels.width)
            let y = body.minY < tip.y ? body.minY - edge >= 0 : body.maxY + edge <= CGFloat(pixels.height)
            return x && y
        }
        let others = [orientation(up: !up, right: right), orientation(up: up, right: !right), orientation(up: !up, right: !right)]
        return others.first { fits($0) && !covers($0) } ?? byEdges
    }

    static func orientation(up: Bool, right: Bool) -> Orientation {
        switch (up, right) {
        case (true, true): return .upRight
        case (true, false): return .upLeft
        case (false, true): return .downRight
        case (false, false): return .downLeft
        }
    }

    /// Sets every digit in a person's pin face at the size a teardrop `side` px across wears them, so the
    /// face's tables are read before the first pin needs them. It can run off the main thread.
    static func readFace(side: CGFloat, style: PinStyle) {
        _ = letters("0123456789", centredIn: CGRect(x: 0, y: 0, width: side, height: side), size: side * style.numberSize,
                    widest: .greatestFiniteMagnitude, agent: false, weight: style.numberWeight)
    }

    /// The face the number is set in, at `weight`, 100 to 900: a person's in SF Pro Rounded and an
    /// agent's in SF Mono, as their notes are by default.
    private static func face(agent: Bool, weight: CGFloat) -> CTFontDescriptor {
        let system = NSFont.systemFont(ofSize: 0, weight: UITweaks.weight(weight, fallback: UITweaks().pinNumberWeight)).fontDescriptor
        return (system.withDesign(agent ? .monospaced : .rounded) ?? system) as CTFontDescriptor
    }

    static func letters(_ words: String, centredIn square: CGRect, size: CGFloat, widest: CGFloat, agent: Bool, weight: CGFloat) -> CGPath {
        let face = face(agent: agent, weight: weight)
        func line(_ size: CGFloat) -> (line: CTLine, font: CTFont, width: CGFloat) {
            let font = CTFontCreateWithFontDescriptor(face, size, nil)
            let line = CTLineCreateWithAttributedString(NSAttributedString(string: words, attributes: [.font: font]))
            return (line, font, CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil)))
        }
        var set = line(size)
        if set.width > widest { set = line(size * widest / set.width) }
        let origin = CGPoint(x: square.midX - set.width / 2, y: square.midY + CTFontGetCapHeight(set.font) / 2)
        let path = CGMutablePath()
        for run in (CTLineGetGlyphRuns(set.line) as? [CTRun]) ?? [] {
            for case let outline? in NoteTag.GlyphRun(run, at: origin)?.outlines ?? [] { path.addPath(outline) }
        }
        return path
    }

    func lettering(_ face: PinFace, style: PinStyle) -> CGPath {
        switch face {
        case .number: return number
        case .logo: return CGMutablePath()
        case .letter(let letter):
            return Self.letters(letter, centredIn: square, size: square.height * style.numberSize, widest: square.height * style.numberWidth, agent: true,
                                weight: style.numberWeight)
        }
    }

    /// The teardrop as a mark's shape, so it is drawn inside the same white edge with the same shadows.
    var shape: MarkShape { MarkShape(stroked: nil, filled: body, lineWidth: 0) }
}

extension Pin {
    func draw(in ctx: CGContext, pixels: PixelSize, pointScale: CGFloat, markStyle: MarkStyle, pieceNumbers: [CGRect] = []) {
        draw(PinTeardrop(self, in: pixels, pointScale: pointScale, markStyle: markStyle, pieceNumbers: pieceNumbers),
             in: ctx, pointScale: pointScale, markStyle: markStyle)
    }

    func draw(_ drop: PinTeardrop, in ctx: CGContext, pointScale: CGFloat, markStyle: MarkStyle) {
        ctx.saveGState()
        defer { ctx.restoreGState() }
        ctx.setLineJoin(.round)
        drop.shape.drawLifted(in: ctx, color: markStyle.painting(maker, resolved: isResolved).color(color), pointScale: pointScale, markStyle: markStyle)
        ctx.setFillColor(markStyle.wordColor.cgColor)
        ctx.addPath(drop.number)
        ctx.fillPath()
    }
}
