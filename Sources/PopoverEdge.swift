import AppKit
import QuartzCore

/// A view that holds what is drawn at a popover's outline, and lets every press through.
@MainActor
final class PopoverEdge: NSView {
    init(_ drawing: CALayer) {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.addSublayer(drawing)
        setAccessibilityElement(false)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

private let still: [String: CAAction] = ["path": NSNull(), "shadowPath": NSNull(), "position": NSNull(), "colors": NSNull(), "locations": NSNull()]

/// The mask that cuts a popover's content to its outline.
final class PopoverCut: CAShapeLayer {
    override init() {
        super.init()
        shadowColor = .black
        shadowOffset = .zero
        actions = ["path": NSNull(), "fillColor": NSNull(), "shadowPath": NSNull(), "shadowRadius": NSNull(), "shadowOpacity": NSNull()]
    }

    override init(layer: Any) { super.init(layer: layer) }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// With a soft edge the content fades out inside `outline` over that many points: the mask is then only a blurred shadow,
    /// drawn in from the outline by half of them.
    func cut(to outline: CGPath, softEdge: CGFloat) {
        let box = outline.boundingBoxOfPath, isSoft = softEdge > 0.3 && box.width > softEdge && box.height > softEdge
        fillColor = isSoft ? nil : .black
        shadowOpacity = isSoft ? 1 : 0
        path = outline
        guard isSoft else { return }
        var drawnIn = CGAffineTransform(translationX: box.midX, y: box.midY)
            .scaledBy(x: 1 - softEdge / box.width, y: 1 - softEdge / box.height)
            .translatedBy(x: -box.midX, y: -box.midY)
        shadowPath = outline.copy(using: &drawnIn)
        shadowRadius = softEdge / 4
    }
}

/// The shadow a popover casts and a hairline round it, both outside its outline alone, so the glass does not take them in.
/// macOS would cast the window's own shadow from all the window draws. That includes the soft shadow of Liquid Glass, so
/// it drew its line a few points below the popover.
final class PopoverShadow: CALayer {
    /// How far it reaches past the outline.
    static let room: CGFloat = 44
    private let cast = CALayer()
    private let hairline = CAShapeLayer()
    private let outside = CAShapeLayer()

    override init() {
        super.init()
        cast.shadowColor = .black
        cast.shadowOpacity = 0.35
        cast.shadowRadius = 12
        cast.shadowOffset = CGSize(width: 0, height: 8)
        hairline.fillColor = nil
        hairline.strokeColor = CGColor(gray: 0, alpha: 0.35)
        hairline.lineWidth = 1
        outside.fillRule = .evenOdd
        for part in [cast, hairline, outside] { part.actions = still }
        addSublayer(cast)
        addSublayer(hairline)
        mask = outside
    }

    override init(layer: Any) { super.init(layer: layer) }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func follow(_ path: CGPath, in size: CGSize) {
        cast.shadowPath = path
        hairline.path = path
        let around = CGMutablePath(rect: CGRect(origin: .zero, size: size), transform: nil)
        around.addPath(path)
        outside.path = around
    }
}

/// The light a popover brings out of its marker, in the marker's colour: a glow at the arrow, and a line that runs out along
/// the edge. Both are bright as it opens and faint once it is still, where they keep the arrow in sight on a dark page.
final class PopoverLight: CALayer {
    var color: SRGB { didSet { shine() } }
    /// How far the popover still is from its place, 1 as it leaves the marker.
    var fresh: CGFloat = 1 { didSet { if fresh != oldValue { shine() } } }
    private let glow = CAGradientLayer()
    private let line = CAGradientLayer()
    private let onEdge = CAShapeLayer()
    private let inside = CAShapeLayer()
    private static let glowReach: CGFloat = 74
    /// How far the line runs: as the popover sets out, and once it is still.
    private static let lineReach: (fresh: CGFloat, still: CGFloat) = (100, 190)

    init(_ color: SRGB) {
        self.color = color
        super.init()
        for (light, reach) in [(glow, Self.glowReach), (line, Self.lineReach.still)] {
            light.type = .radial
            light.startPoint = CGPoint(x: 0.5, y: 0.5)
            light.endPoint = CGPoint(x: 1, y: 1)
            light.bounds.size = CGSize(width: 2 * reach, height: 2 * reach)
            addSublayer(light)
        }
        onEdge.fillColor = nil
        onEdge.strokeColor = .black
        // Its outer half is cut away.
        onEdge.lineWidth = 2.6
        for part in [glow, line, onEdge, inside] { part.actions = still }
        line.mask = onEdge
        mask = inside
        shine()
    }

    override init(layer: Any) {
        color = (layer as? PopoverLight)?.color ?? SRGB(red: 0, green: 0, blue: 0)
        super.init(layer: layer)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// `tip` is the arrow's.
    func follow(_ path: CGPath, from tip: CGPoint) {
        inside.path = path
        glow.position = tip
        line.position = tip
        var ontoLine = CGAffineTransform(translationX: Self.lineReach.still - tip.x, y: Self.lineReach.still - tip.y)
        onEdge.path = path.copy(using: &ontoLine)
    }

    private func shine() {
        func between(_ still: CGFloat, _ setOut: CGFloat) -> CGFloat { still + (setOut - still) * fresh }
        let white = SRGB(red: 1, green: 1, blue: 1)
        func light(_ whiter: CGFloat, _ alpha: CGFloat) -> CGColor { color.mixed(with: white, by: whiter).cgColor.copy(alpha: alpha) ?? .clear }
        glow.colors = [light(0, between(0.13, 0.5)), light(0, 0)]
        line.colors = [light(0.43, 1), light(0.16, between(0.3, 0.85)), light(0, 0)]
        let end = between(1, Self.lineReach.fresh / Self.lineReach.still)
        line.locations = [0, 0.45 * end, end].map { NSNumber(value: Double($0)) }
    }
}
