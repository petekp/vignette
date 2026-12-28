import AppKit
import Metal
import QuartzCore

/// A view whose pins are lit from a pointer of its own and drawn at a share of their full size, as live ink's demo
/// draws them on its small Mac's screen. A pin gel hosted in it takes the light and the lengths of its look from here.
@MainActor
protocol GelStage: NSView {
    /// Where the light over the stage's pointer hangs, in the view's coordinates, or nil when it shows none.
    var lampOnStage: CGPoint? { get }
    /// The share of their full size the stage's pins are drawn at.
    var pinScale: CGFloat { get }
}

/// Comments' gel in the editor: live ink's material (`InkGelPieces.metal`) on the pins' teardrops, on their
/// areas' outlines and on the rim of a hover card, each in its pin's colour and lit from the
/// pointer. Each shape is a rounded box: a teardrop is its square with every corner but the tip's
/// rounded to half its side, and an outline or a rim is a rod along a box's edge. Each lies over those before it in its layer,
/// and is kept only where its light reaches (`PinGelPieces`). The editor keeps its areas'
/// outlines in a layer under its teardrops' (`EditorPins`). `show` draws new shapes in the transaction that places them, and live
/// ink's clock (`InkClock`) redraws them as the pointer moves.
@MainActor
final class PinGel: CALayer, GelLayer {
    /// The most colours one layer draws; a shape in a colour past them takes the last one's.
    static let colours = 8

    /// The view whose window the gel is shown in, for the pointer's place over it.
    weak var host: NSView?
    private let pieces: PinGelPieces
    /// The parent of the pieces' layers, sized to the gel's frame.
    private var gel: CALayer { pieces.layer }
    /// The shapes, from the corner of the gel's frame.
    private var shown: [Shape]?
    /// Whether `pieces` holds `shown`'s shapes, in the settings now in force.
    private var isLaid = false
    private var palette: [SIMD4<Float>] = []
    /// What its glass bends, for the next shapes it is given, or nil for clear glass.
    var behind: PinBackdrop.Behind?
    private var shownBehind: PinBackdrop.Placed?
    /// Whether it draws its shapes as a pin's thinking light (`LivePinLight`), in the look for what the first lies on.
    var isLight = false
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
    /// it is given. Shapes that only moved together move the drawing, which then waits for the clock to
    /// light it from the pointer's new place. `moving` says the shapes changed with something else on
    /// screen, as an outline does with a zoom's step or a drag, so a draw holds the clock off (`clockHold`).
    func show(_ shapes: [Shape], within: CGRect? = nil, moving: Bool) {
        if place(shapes, within: within, moving: moving) { Self.draw([self]) }
    }

    /// Takes `shapes` as `show` does but leaves the drawing to `draw`. False when there is nothing new to draw.
    func place(_ shapes: [Shape], within: CGRect?, redraw: Bool = false, moving: Bool) -> Bool {
        clip = within
        let reach = Self.reach(of: shapes).map { within.map($0.intersection) ?? $0 }
        guard let reach, !reach.isEmpty else {
            shown = nil
            gel.isHidden = true
            pieces.clear()
            return false
        }
        // On a grid of `frameStep`, so a zoom or a drag changes the frame's size, and with it the size of a sheet
        // the size of the gel, only now and then.
        let step = Self.frameStep
        let minX = (reach.minX / step).rounded(.down) * step, minY = (reach.minY / step).rounded(.down) * step
        let frame = CGRect(x: minX, y: minY, width: ((reach.maxX - minX) / step).rounded(.up) * step,
                           height: ((reach.maxY - minY) / step).rounded(.up) * step)
        let local = shapes.map { $0.offsetBy(dx: -frame.minX, dy: -frame.minY) }
        let placed = behind?.placed(from: frame, scale: contentsScale)
        let staysLaid = !redraw && shown == local && gel.frame.size == frame.size
        let same = staysLaid && placed?.isSame(as: shownBehind) ?? (shownBehind == nil)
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
            needsGel = true
            InkClock.shared.wake()
            return false
        }
        if !staysLaid { isLaid = false }
        (shown, shownBehind) = (local, placed)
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

        /// The margin of a shape `height` high, pt. It grows from one of `PinHeight.rooms` to the next, so a rise does not
        /// lay out a picture of another size at each step.
        func margin(at height: CGFloat) -> CGFloat {
            // A spring passes its target by less than half a point.
            let room = PinHeight.rooms(elevation).first { height <= $0 + 0.5 } ?? height
            return GlassLook.reach(at: room, softness: softness) + 2
        }

        /// The margin of a marker at rest.
        var atRest: CGFloat { margin(at: elevation) }
    }

    static var margins: Margins {
        let ui = Settings.shared.data.ui
        return Margins(elevation: ui.pinElevation, softness: ui.pinShadowSoftness)
    }

    /// When `show` last drew shapes that changed with something else on screen.
    private var movedAt: CFTimeInterval = -.infinity
    /// How long the clock leaves the gel alone after `show` drew shapes that changed with something else
    /// on screen. With both drawing during a zoom, the outline often showed another step than the picture's.
    /// A redraw the clock asks for meanwhile, such as for a
    /// pointer move, waits for the hold to end. Other draws leave the clock lighting the gel each frame,
    /// so the light follows a pointer that moves on as an outline comes or goes.
    private static let clockHold: CFTimeInterval = 0.3
    private var shownAt: CFTimeInterval = -.infinity

    /// Draws the shapes `gels` were given by `place` in the transaction that placed them. They share one command
    /// buffer, since the main thread waits for each to be scheduled.
    static func draw(_ gels: [PinGel]) {
        guard !gels.isEmpty, let commands = InkGel.metal?.queue.makeCommandBuffer() else { return }
        let drawn = gels.compactMap { $0.draw(time: InkClock.shared.time, onClock: false, into: commands) }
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

    var isVisible: Bool {
        guard let window = host?.window, window.isVisible, window.occlusionState.contains(.visible), !gel.isHidden else { return false }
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
        isLaid = false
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
        return draw(time: time, onClock: true, into: commands)
    }

    private func draw(time: CFTimeInterval, onClock: Bool, into commands: MTLCommandBuffer) -> GelDrawable? {
        guard let metal = InkGel.metal, let shown, !gel.isHidden, gel.bounds.width > 0, gel.bounds.height > 0 else { return nil }
        needsGel = false
        let ui = Settings.shared.data.ui
        let scale = contentsScale
        let size = CGSize(width: (gel.bounds.width * scale).rounded(), height: (gel.bounds.height * scale).rounded())
        lay(shown, size: size, device: metal.device)
        var uniforms = InkGel.uniforms(ui, size: size, scale: scale, time: time, override: nil, ground: 0)
        let stage = host as? GelStage, pinScale = stage?.pinScale ?? 1
        let lamp = if let stage { lampOnStage(stage) } else {
            onScreen().map { CGPoint(x: InkClock.shared.lamp.x - $0.minX, y: StateReport.primaryHeight - InkClock.shared.lamp.y - $0.minY) }
        }
        if let lamp {
            uniforms.pointer = SIMD4(Float(lamp.x * scale), Float(lamp.y * scale), Float(ui.inkGelPointerHeight * pinScale * scale), Float(ui.inkGelPointerLight))
        }
        let look = GlassLook(light: Float(ui.pinLight), point: Float(scale * pinScale), onlyLight: isLight ? 1 : 0,
                             softness: Float(ui.pinShadowSoftness), strength: Float(ui.pinShadowStrength))
        var behind = shownBehind
        behind?.glass.bend = Float(ui.pinBend)
        guard pieces.encode(uniforms, look: look, behind: behind, palette: palette, inStep: !onClock, into: commands) else {
            logMissedDraw(onClock: onClock)
            // The pieces still show the last shapes, so the clock's next tick draws these.
            pieces.stay()
            (needsGel, movedAt) = (true, -.infinity)
            InkClock.shared.wake()
            return nil
        }
        return .pieces(pieces)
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
        pieces.lay(boxes(of: shapes), within: CGRect(origin: .zero, size: size),
                   longest: CGSize(width: max(size.width, host.width * scale), height: max(size.height, host.height * scale)),
                   scale: scale, device: device)
        isLaid = true
    }

    /// The stage's light from the corner of the gel's frame, in points.
    private func lampOnStage(_ stage: GelStage) -> CGPoint? {
        guard let lamp = stage.lampOnStage, let stageLayer = stage.layer else { return nil }
        let at = gel.convert(lamp, from: stageLayer)
        return CGPoint(x: at.x - gel.bounds.minX, y: at.y - gel.bounds.minY)
    }

    /// The gel's frame on the screen, in global top-left points.
    private func onScreen() -> CGRect? {
        guard let view = host, let viewLayer = view.layer, let window = view.window else { return nil }
        // A view's layer runs as the view does, so the rect is in the view's coordinates.
        let inView = gel.convert(gel.bounds, to: viewLayer)
        return StateReport.flipped(window.convertToScreen(view.convert(inView, to: nil)))
    }

    /// `shapes` in px, each with the pixels its light reaches: a box's whole rect, a rod's band along each
    /// side, each wider by its `margin`. Each tint's colours go in the palette once, light and then deep, with how far it
    /// turns to the deep one.
    private func boxes(of shapes: [Shape]) -> [PinGelPieces.Box] {
        let scale = contentsScale, margins = Self.margins
        var colours: [Tint] = []
        func sides(_ r: CGRect) -> SIMD4<Float> { SIMD4(Float(r.minX * scale), Float(r.minY * scale), Float(r.maxX * scale), Float(r.maxY * scale)) }
        // Shapes that melt together are drawn in one piece.
        let whole = shapes.contains { $0.melt != nil } ? Self.reach(of: shapes) : nil
        let boxes = shapes.map { shape in
            let colour = colours.firstIndex(where: { $0.color == shape.tint.color && $0.deep == shape.tint.deep && $0.turns == shape.tint.turns }) ?? {
                guard colours.count < Self.colours else { return Self.colours - 1 }
                colours.append(shape.tint)
                return colours.count - 1
            }()
            let ground = Int((min(max(shape.tint.ground, 0), 1) * 63).rounded())
            let tint = (shape.sharp.map { $0.rawValue + 1 } ?? 0) + colour * 8 + ground * 64
            let rect = shape.rect, margin = margins.margin(at: shape.height)
            let radius = min(shape.radius, rect.width / 2, rect.height / 2) * scale
            // With no sharp corner it is how round every corner looks.
            let sharpRadius = shape.sharp == nil ? min((shape.rounding ?? shape.radius) * scale, radius) : min(shape.sharpRadius * scale, radius)
            let square = shape.rod == nil ? Self.squareness(round: sharpRadius, radius: radius) : 0
            // A band reaches past the rod by the margin, and in past a rounded corner's curve.
            let band = shape.rod.map { $0 / 2 + margin + shape.radius }
            let outer = whole ?? shape.filled.insetBy(dx: -(band ?? margin), dy: -(band ?? margin))
            let hole = band.map { outer.insetBy(dx: 2 * $0, dy: 2 * $0) } ?? .null
            var box = PinGelPieces.Box(centre: SIMD2(Float(rect.midX * scale), Float(rect.midY * scale)),
                                    extent: SIMD2(Float(rect.width / 2 * scale), Float(rect.height / 2 * scale)),
                                    look: SIMD4(Float(radius), Float(tint), Float((shape.rod ?? 0) / 2 * scale), Float(sharpRadius)),
                                    outer: sides(outer), hole: hole.isNull ? .zero : sides(hole),
                                    melt: SIMD4(Float((shape.melt?.neck ?? 0) * scale), Float(square), whole == nil ? 0 : 1, shape.isPlain ? 1 : 0))
            let light = shape.light, resolved: CGFloat = shape.tint.isResolved ? 1 : 0
            box.state = SIMD4(Float(light.glow * (1 - 0.55 * resolved)), Float(light.full), Float(light.out), Float(light.works))
            box.more = SIMD4(Float(resolved), Float(shape.height), shape.isBeneath ? 1 : 0, 0)
            if let drop = shape.drop {
                let tail = drop.stretch.undone(drop.tail), undoing = drop.stretch.undoing
                box.extent = SIMD2(Float(tail.dx * scale), Float(tail.dy * scale))
                box.stretch = SIMD4(Float(undoing.xx), Float(undoing.xy), Float(undoing.yy), 1)
            }
            return box
        }
        palette = colours.flatMap { tint -> [SIMD4<Float>] in
            let c = tint.color, share = GelLook.deepShare, d = tint.deep ?? SRGB(red: c.red * share, green: c.green * share, blue: c.blue * share)
            return [SIMD4(Float(c.red), Float(c.green), Float(c.blue), 1), SIMD4(Float(d.red), Float(d.green), Float(d.blue), Float(tint.turns))]
        }
        return boxes
    }

    /// How far a corner of a body `radius` round goes from round, 0, to square, 1, to look `round` round (`swelling` in InkGelPieces.metal).
    private static func squareness(round: CGFloat, radius: CGFloat) -> CGFloat {
        guard radius > 0, round < radius else { return 0 }
        // Where the corner crosses its diagonal, in shares of the radius, and how much of the square corner's swell puts it there.
        let m = 1 - round / radius * (1 - CGFloat(0.5).squareRoot()), xy = m * m, rest = 1 - xy
        let whole = xy * xy * xy / (xy + 0.35 * rest * rest)
        return min(max((2 * xy - 1) / whole, 0), 1)
    }
}
