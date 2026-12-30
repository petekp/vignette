import AppKit
import Metal
import QuartzCore

/// A view whose pins are drawn at a share of their full size, as live ink's demo draws them on its small Mac's screen.
/// A pin gel hosted in it takes the lengths of its look from here.
@MainActor
protocol GelStage: NSView {
    /// The share of their full size the stage's pins are drawn at.
    var pinScale: CGFloat { get }
}

/// Comments' gel in the editor: live ink's material (`InkGelPieces.metal`) on the pins' teardrops, on their
/// areas' outlines and on the rim of a hover card, each in its pin's colour. Each shape is a rounded box: a teardrop is
/// its square with every corner but the tip's
/// rounded to half its side, and an outline or a rim is a rod along a box's edge. Each lies over those before it in its layer,
/// and is kept only where its light reaches (`PinGelPieces`). The editor keeps its areas'
/// outlines in a layer under its teardrops' (`EditorPins`). `show` draws new shapes in the transaction that places them, and live
/// ink's clock (`InkClock`) draws them again after a tweak or a draw that found no picture.
@MainActor
final class PinGel: CALayer, GelLayer {
    /// The view whose window the gel is shown in.
    weak var host: NSView?
    private let pieces: PinGelPieces
    /// The parent of the pieces' layers, sized to the gel's frame.
    private var gel: CALayer { pieces.layer }
    /// The shapes, from the corner of the gel's frame.
    private var shown: [Shape]?
    /// Whether `pieces` holds `shown`'s shapes, in the settings now in force.
    private var isLaid = false
    /// What its glass bends, for the next shapes it is given, or nil for clear glass.
    var behind: PinBackdrop.Behind?
    private var shownBehind: PinBackdrop.Placed?
    /// Its shapes by the marker they belong to, in the order of the last ones, for a gel whose markers are scaled each about its tip.
    var markers: [Marker] = []

    /// The next `shapes` of a gel, and the point in its coordinates that they are scaled about.
    struct Marker {
        let shapes: Int
        let tip: CGPoint
    }

    /// Makes room in its pictures for the pins that will melt into its marker, so none is made as they do.
    func makeRoom() { pieces.makesRoom = true }

    /// Shows each marker at `size` times the size it is drawn at.
    func scaleMarkers(to size: CGFloat) { pieces.scaleMarkers(to: size) }

    /// Whether it draws its shapes as a pin's thinking light (`LivePinLight`), in the look for what the first lies on.
    var isLight = false
    /// The thinking light that goes round its first shape, drawn with it, for the next shapes it is given.
    var tide: Tide?
    private var shownTide: Tide?
    private(set) var needsGel = false
    private var clocked = false

    /// `name` is the layer's name in the log. `mostLayers` is how many pieces of it get a layer each.
    init(scale: CGFloat, name: String, mostLayers: Int = PinGelPieces.mostLayers) {
        pieces = PinGelPieces(mostLayers: mostLayers)
        super.init()
        pieces.shrank = { [weak self] in
            self?.needsGel = true
            InkClock.shared.wake()
        }
        self.name = name
        anchorPoint = .zero
        allowsGroupOpacity = false
        gel.actions = ["position": NSNull(), "bounds": NSNull()]
        addSublayer(gel)
        setScale(scale)
    }

    override init(layer: Any) {
        guard let copied = layer as? PinGel else { fatalError("Core Animation copies a layer from one of its own class") }
        pieces = copied.pieces
        super.init(layer: layer)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func setScale(_ scale: CGFloat) {
        guard scale != contentsScale else { return }
        contentsScale = scale
        gel.contentsScale = scale
        if let shown, place(shown.map({ $0.offsetBy(dx: gel.frame.minX, dy: gel.frame.minY) }), within: clip,
                            redraw: true, moving: false) {
            Self.draw([self])
        }
    }

    /// Where the gel may reach, in this layer's coordinates.
    private var clip: CGRect?

    /// Draws `shapes`, in this layer's coordinates, unless they are drawn already, cut to `within` when
    /// it is given. Shapes that only moved together move the drawing. `moving` says the shapes changed with something
    /// else on screen, as an outline does with a zoom's step or a drag, so a draw holds the clock off (`clockHold`).
    func show(_ shapes: [Shape], within: CGRect? = nil, moving: Bool) {
        if place(shapes, within: within, moving: moving) { Self.draw([self]) }
    }

    /// Takes `shapes` as `show` does but leaves the drawing to `draw`. False when there is nothing new to draw.
    func place(_ shapes: [Shape], within: CGRect?, redraw: Bool = false, moving: Bool) -> Bool {
        clip = within
        let reach = Self.reach(of: shapes).map { within.map($0.intersection) ?? $0 }
        guard let reach, !reach.isEmpty else {
            (shown, shownBehind, shownTide, behind, needsGel) = (nil, nil, nil, nil, false)
            gel.isHidden = true
            pieces.clear()
            return false
        }
        // On a grid of `frameStep`, so a zoom or a drag changes the frame's size, and with it the size of a sheet
        // the size of the gel, only now and then. A pin's light is one piece, cut to what `within` shows of it.
        let step = isLight ? 1 : Self.frameStep
        let minX = (reach.minX / step).rounded(.down) * step, minY = (reach.minY / step).rounded(.down) * step
        let frame = CGRect(x: minX, y: minY, width: ((reach.maxX - minX) / step).rounded(.up) * step,
                           height: ((reach.maxY - minY) / step).rounded(.up) * step)
        let local = shapes.map { $0.offsetBy(dx: -frame.minX, dy: -frame.minY) }
        let placed = behind?.placed(from: frame, scale: contentsScale)
        let staysLaid = !redraw && shown == local && gel.frame.size == frame.size
        let same = staysLaid && tide == shownTide && placed?.isSame(as: shownBehind) ?? (shownBehind == nil)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        gel.isHidden = false
        gel.frame = frame
        CATransaction.commit()
        if !clocked {
            clocked = true
            InkClock.shared.add(self)
        }
        guard !same else {
            pieces.moveAlong()
            if needsGel { InkClock.shared.wake() }
            return false
        }
        if !staysLaid { isLaid = false }
        (shown, shownBehind, shownTide) = (local, placed, tide)
        if moving { movedAt = CACurrentMediaTime() }
        return true
    }

    /// Makes one picture of those a run of drawings needs, such as a fold's. False when it has them all.
    func makeSpare() -> Bool { InkGel.metal.map { pieces.makeSpare($0.device) } ?? false }

    private static let frameStep: CGFloat = 32

    /// The box `shapes` and their light fill, in the coordinates they are given in, or nil for no shapes.
    static func reach(of shapes: [Shape]) -> CGRect? {
        let margins = margins
        return shapes.filter { !$0.isBeneath }.map { shape in
            // Two shapes that melt together bulge by up to a quarter of the neck.
            let past = (shape.rod ?? 0) + margins.margin(at: shape.height) + (shape.melt?.neck ?? 0) / 4
            return shape.filled.insetBy(dx: -past, dy: -past)
        }
            .reduce(nil) { $0?.union($1) ?? $1 }
    }

    /// How far past shapes their shadows and the light they throw reach, in the settings now in force.
    struct Margins {
        let elevation, softness: CGFloat

        init(_ ui: UITweaks) { (elevation, softness) = (ui.pinElevation, ui.pinShadowSoftness) }

        /// The margin of a shape `height` high, pt. It grows from one of `PinHeight.rooms` to the next, so a rise does not
        /// lay out a picture of another size at each step.
        func margin(at height: CGFloat) -> CGFloat {
            // A spring passes its target by less than half a point.
            let room = PinHeight.rooms(elevation).first { height <= $0 + 0.5 } ?? height
            return GlassLook.reach(at: room, softness: softness) + 2
        }

        /// The margin of an outline, at whose edge its light is less than half a step of a colour. Every pixel of it costs, and
        /// the outlines of many areas have most of the pixels.
        func outline(at height: CGFloat) -> CGFloat { GlassLook.reach(at: height, softness: softness, share: 0.87) + 1 }

        /// The margin of a marker at rest.
        var atRest: CGFloat { margin(at: elevation) }
    }

    static var margins: Margins { Margins(Settings.shared.data.ui) }

    /// When `show` last drew shapes that changed with something else on screen.
    private var movedAt: CFTimeInterval = -.infinity
    /// How long the clock leaves the gel alone after `show` drew shapes that changed with something else
    /// on screen. With both drawing during a zoom, the outline often showed another step than the picture's.
    /// A redraw the clock asks for meanwhile, such as for a tweak, waits for the hold to end.
    private static let clockHold: CFTimeInterval = 0.3
    private var shownAt: CFTimeInterval = -.infinity

    /// Draws the shapes `gels` were given by `place` in the transaction that placed them. They share one command
    /// buffer, since the main thread waits for each to be scheduled.
    static func draw(_ gels: [PinGel]) {
        guard !gels.isEmpty, let metal = InkGel.metal else { return }
        guard let commands = metal.queue.makeCommandBuffer() else {
            for gel in gels { gel.needsGel = true }
            return InkClock.shared.wake()
        }
        let drawn = gels.compactMap { $0.draw(onClock: false, into: commands) }
        guard !drawn.isEmpty else { return }
        GelDrawable.show(drawn, drawnBy: commands)
        for gel in gels { gel.shownAt = CACurrentMediaTime() }
    }

    /// When a draw last logged what it missed, and how many misses it left out since, so a stall
    /// writes one line a second.
    private static var lastMiss: (at: CFTimeInterval, unlogged: Int) = (-.infinity, 0)

    private func logMissedDraw(onClock: Bool) {
        let now = CACurrentMediaTime()
        guard now - Self.lastMiss.at >= 1 else {
            Self.lastMiss.unlogged += 1
            return
        }
        Log.write("[gel] \(name ?? "pin gel") \(onClock ? "clock" : "show") draw got no picture to draw into, frame \(gel.frame), \(Self.lastMiss.unlogged) more unlogged")
        Self.lastMiss = (now, 0)
    }

    // MARK: GelLayer

    /// Called when the screen was read again, on a pin whose edge is chosen from the screen behind it.
    var screenRead: (() -> Void)?
    var readsScreen: Bool { screenRead != nil }
    var drifts: Bool { false }

    var waitsInSight: Bool { needsGel && isWindowInSight }
    private var isWindowInSight: Bool { host?.window.map { $0.isVisible && $0.occlusionState.contains(.visible) } ?? false }

    var isVisible: Bool {
        guard isWindowInSight, !gel.isHidden else { return false }
        var layer: CALayer? = self
        while let current = layer {
            if current.isHidden || current.opacity <= 0 { return false }
            if current.superlayer == nil { return current !== self }
            layer = current.superlayer
        }
        return false
    }

    func isEasing(at now: CFTimeInterval) -> Bool { false }

    func settingsChanged() {
        guard let shown else { return }
        // A softer shadow reaches further, so the frame is worked out again.
        _ = place(shown.map { $0.offsetBy(dx: gel.frame.minX, dy: gel.frame.minY) }, within: clip, redraw: true, moving: false)
        pieces.stay()
        needsGel = true
    }

    func backdropChanged() { screenRead?() }

    func encode(at now: CFTimeInterval, time: CFTimeInterval, into commands: MTLCommandBuffer) -> GelDrawable? {
        // A bloom's step or an edge's fade drew it at the start of this tick.
        if now - shownAt < 0.004 {
            needsGel = true
            return nil
        }
        guard now - movedAt >= Self.clockHold else {
            // At motion 0 the clock rests once no layer needs the gel, and nothing else draws it again.
            needsGel = true
            return nil
        }
        return draw(onClock: true, into: commands)
    }

    private func draw(onClock: Bool, into commands: MTLCommandBuffer) -> GelDrawable? {
        guard InkGel.metal != nil, shown != nil, !gel.isHidden, gel.bounds.width > 0, gel.bounds.height > 0 else { return nil }
        needsGel = false
        guard encode(inStep: !onClock, into: commands) else {
            logMissedDraw(onClock: onClock)
            // The pieces still show the last shapes, so the clock's next tick draws these.
            pieces.stay()
            (needsGel, movedAt) = (true, -.infinity)
            InkClock.shared.wake()
            return nil
        }
        return .pieces(pieces)
    }

    var hasShapes: Bool { shown != nil && !gel.isHidden }

    /// Draws its shapes into the picture the next drawing takes, and shows nothing.
    func warm(into commands: MTLCommandBuffer) {
        pieces.keepSpares()
        _ = encode(inStep: false, into: commands)
    }

    private func encode(inStep: Bool, into commands: MTLCommandBuffer) -> Bool {
        lay()
        let ui = Settings.shared.data.ui, scale = contentsScale
        let pinScale = (host as? GelStage)?.pinScale ?? 1
        let look = GlassLook(light: Float(ui.pinLight), point: Float(scale * pinScale), onlyLight: isLight ? 1 : 0,
                             softness: Float(ui.pinShadowSoftness), strength: Float(ui.pinShadowStrength))
        var behind = shownBehind
        behind?.glass.bend = Float(ui.pinBend)
        let lit = shownTide.flatMap { tide in shown?.first.map { (tide.glass(on: $0, look: look, scale: scale), tide.shows) } }
        return pieces.encode(look, behind: behind, tide: lit, inStep: inStep, into: commands)
    }

    /// Lays out the pieces of the shapes `place` was given, so the draw that follows only encodes them.
    func lay() {
        guard let metal = InkGel.metal, let shown, !gel.isHidden, gel.bounds.width > 0, gel.bounds.height > 0 else { return }
        let scale = contentsScale
        lay(shown, size: CGSize(width: (gel.bounds.width * scale).rounded(), height: (gel.bounds.height * scale).rounded()), device: metal.device)
    }

    private func lay(_ shapes: [Shape], size: CGSize, device: MTLDevice) {
        guard !isLaid else { return }
        let host = host?.bounds.size ?? .zero, scale = contentsScale
        let (boxes, paints) = boxes(of: shapes)
        pieces.markers = markers.map { PinGelPieces.Marker(boxes: $0.shapes, tip: CGPoint(x: $0.tip.x - gel.frame.minX, y: $0.tip.y - gel.frame.minY)) }
        pieces.lay(boxes, painted: paints, within: CGRect(origin: .zero, size: size),
                   longest: CGSize(width: max(size.width, host.width * scale), height: max(size.height, host.height * scale)),
                   scale: scale, device: device)
        isLaid = true
    }

    /// `shapes` in px, each with the pixels its light reaches: a box's whole rect, a rod's band along each
    /// side, each wider by its `margin`. With them the colours of each tint, once.
    private func boxes(of shapes: [Shape]) -> (boxes: [PinGelPieces.Box], paints: [GlassPaint]) {
        let scale = contentsScale, margins = Self.margins
        var tints: [Tint] = []
        func sides(_ r: CGRect) -> SIMD4<Float> { SIMD4(Float(r.minX * scale), Float(r.minY * scale), Float(r.maxX * scale), Float(r.maxY * scale)) }
        // Shapes that melt together are drawn in one piece.
        let whole = shapes.contains { $0.melt != nil } ? Self.reach(of: shapes) : nil
        let boxes = shapes.map { shape in
            let paint = tints.lastIndex(of: shape.tint) ?? tints.count
            if paint == tints.count { tints.append(shape.tint) }
            let tint = (shape.sharp.map { $0.rawValue + 1 } ?? 0) + paint * 8
            let rect = shape.rect, margin = shape.rod == nil ? margins.margin(at: shape.height) : margins.outline(at: shape.height)
            let radius = min(shape.radius, rect.width / 2, rect.height / 2) * scale
            // With no sharp corner it is how round every corner looks.
            let sharpRadius = shape.sharp == nil ? min((shape.rounding ?? shape.radius) * scale, radius) : min(shape.sharpRadius * scale, radius)
            let square = shape.rod == nil ? Self.squareness(round: sharpRadius, radius: radius) : 0
            let past = (shape.rod ?? 0) / 2 + margin
            let outer = whole ?? shape.filled.insetBy(dx: -past, dy: -past)
            // Inside, a band reaches farther by its corners, where the light of two sides meets.
            let hole = shape.rod == nil ? .null : shape.filled.insetBy(dx: past + shape.radius, dy: past + shape.radius)
            var box = PinGelPieces.Box(centre: SIMD2(Float(rect.midX * scale), Float(rect.midY * scale)),
                                    extent: SIMD2(Float(rect.width / 2 * scale), Float(rect.height / 2 * scale)),
                                    look: SIMD4(Float(radius), Float(tint), Float((shape.rod ?? 0) / 2 * scale), Float(sharpRadius)),
                                    outer: sides(outer), hole: hole.isNull ? .zero : sides(hole),
                                    melt: SIMD4(Float((shape.melt?.neck ?? 0) * scale), Float(square), whole == nil ? 0 : 1, shape.isPlain ? 1 : 0))
            let light = shape.light
            box.state = SIMD4(Float(light.glow * (shape.tint.isResolved ? 0.45 : 1)), Float(light.full), Float(light.out), Float(light.works))
            box.more = SIMD2(Float(shape.height), shape.isBeneath ? 1 : 0)
            if let drop = shape.drop {
                let tail = drop.stretch.undone(drop.tail), undoing = drop.stretch.undoing
                box.extent = SIMD2(Float(tail.dx * scale), Float(tail.dy * scale))
                box.stretch = SIMD4(Float(undoing.xx), Float(undoing.xy), Float(undoing.yy), 1)
            }
            return box
        }
        return (boxes, tints.map(GlassPaint.init))
    }

    /// How far a corner of a body `radius` round goes from round, 0, to square, 1, to look `round` round (`swelling` in InkGelSurface.h).
    private static func squareness(round: CGFloat, radius: CGFloat) -> CGFloat {
        guard radius > 0, round < radius else { return 0 }
        // Where the corner crosses its diagonal, in shares of the radius, and how much of the square corner's swell puts it there.
        let m = 1 - round / radius * (1 - CGFloat(0.5).squareRoot()), xy = m * m, rest = 1 - xy
        let whole = xy * xy * xy / (xy + 0.35 * rest * rest)
        return min(max((2 * xy - 1) / whole, 0), 1)
    }
}
