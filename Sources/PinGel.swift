import AppKit
import Metal
import QuartzCore

/// Comments' gel in the editor: live ink's material (`InkGel.metal`) on the pins' teardrops, on their
/// areas' outlines and on the rim of a hover card, each in its pin's colour and lit from the
/// pointer. Each shape is a rounded box: a teardrop is its square with every corner but the tip's
/// rounded to half its side, bevelled on top, and domed where `dome` is above 0, and an outline or a
/// rim is a rod along a box's edge. The shapes of one layer are one surface, as live ink's line and
/// its head are, and a redraw costs two passes however many shapes it holds. The editor keeps its areas'
/// outlines in a layer under its teardrops' (`EditorPins`), so a rod passes under a teardrop rather than joining it. `show` draws new shapes in the transaction that places them, and live
/// ink's clock (`InkClock`) redraws them as the pointer moves and while the material drifts.
@MainActor
final class PinGel: CALayer, GelLayer {
    /// A corner of a box, with y down.
    enum Corner: Int {
        case topLeft, topRight, bottomRight, bottomLeft

        init(right: Bool, bottom: Bool) {
            self = bottom ? (right ? .bottomRight : .bottomLeft) : (right ? .topRight : .topLeft)
        }
    }

    struct Shape: Equatable {
        var rect: CGRect
        var radius: CGFloat
        /// The corner drawn square, as a teardrop's tip is.
        var sharp: Corner?
        /// The rod's width along the box's edge, or nil for the box itself.
        var rod: CGFloat?
        /// The radius of the dome on the box's top, in pt; a rod has none.
        var dome: CGFloat = 0
        var tint: Tint

        /// The body of `teardrop`, domed `dome` pt.
        static func body(of teardrop: PinTeardrop, dome: CGFloat, tint: Tint) -> Shape {
            let square = teardrop.square
            let tip = Corner(right: teardrop.tip.x > square.midX, bottom: teardrop.tip.y > square.midY)
            return Shape(rect: square, radius: min(square.width, square.height) / 2, sharp: tip, rod: nil, dome: dome, tint: tint)
        }

        /// A rod `width` wide centred on `rect`'s edge, square at its inner corners.
        static func outline(_ rect: CGRect, width: CGFloat, tint: Tint) -> Shape {
            Shape(rect: rect, radius: 0, sharp: nil, rod: width, tint: tint)
        }

        func offsetBy(dx: CGFloat, dy: CGFloat) -> Shape {
            var moved = self
            moved.rect = rect.offsetBy(dx: dx, dy: dy)
            return moved
        }
    }

    struct Tint: Equatable {
        var color: SRGB
        /// 0 for the gel's light edge, over dark content, and 1 for its deep edge, over light content.
        var deepness: CGFloat
        /// The deep edge's colour, when it is not `ui.pinGelDeep` of `color`.
        var deep: SRGB? = nil

        /// The gel of a pin `maker` made over `rect` of the picture, in image px: in the pin's colour,
        /// or grey once `resolved`, with its deep edge where that stands out more from `backdrop` there.
        /// `wasDeep` is the edge the same shape took before, which it keeps within `markStyle`'s margin.
        static func pin(_ maker: PinMaker, resolved: Bool, over rect: CGRect, backdrop: LivePacket.Luminance?, markStyle: MarkStyle,
                        wasDeep: Bool? = nil) -> Tint {
            let color = PinShading.color(of: maker, resolved: resolved, markStyle: markStyle)
            let own = PinShading.deepColor(of: maker, resolved: resolved, markStyle: markStyle)
            let share = markStyle.pin.gelDeep
            let deep = own ?? SRGB(red: color.red * share, green: color.green * share, blue: color.blue * share)
            return Tint(color: color, deepness: deepness(of: color, deep: deep, over: rect, backdrop: backdrop, wasDeep: wasDeep,
                                                         margin: markStyle.pin.gelDeepMargin), deep: own)
        }

        /// 1 where `deep` stands out more than `color` from `backdrop` under `rect`, in image px, and 0
        /// elsewhere or with no backdrop. With `wasDeep`, the other edge takes over only by `margin`
        /// (`InkContrast.deepWins(behind:wasDeep:margin:)`).
        static func deepness(of color: SRGB, deep: SRGB, over rect: CGRect, backdrop: LivePacket.Luminance?, wasDeep: Bool? = nil,
                             margin: CGFloat = 0) -> CGFloat {
            guard let brightness = backdrop?.mean(in: rect) else { return 0 }
            let contrast = InkContrast(ice: color.cgColor, deep: deep.cgColor)
            let wins = wasDeep.map { contrast.deepWins(behind: brightness, wasDeep: $0, margin: Double(margin)) } ?? contrast.deepWins(behind: brightness)
            return wins ? 1 : 0
        }

        var isDeep: Bool { deepness >= 0.5 }
    }

    /// The most colours one layer draws; a shape in a colour past them takes the last one's.
    static let colours = 8

    /// The view whose window the gel is shown in, for the pointer's place over it.
    weak var host: NSView?
    private let gel = CAMetalLayer()
    /// The shapes, from the corner of the gel's frame, and whether the material keeps drifting, as it
    /// does on an open pin's outline.
    private var shown: (shapes: [Shape], drifting: Bool)?
    private var vertices: MTLBuffer?
    private var palette: [SIMD4<Float>] = []
    private var vertexCount = 0
    private var targets: (field: MTLTexture, depth: MTLTexture)?
    private(set) var needsGel = false
    private var clocked = false

    /// `name` is the layer's name in the log.
    init(scale: CGFloat, name: String) {
        super.init()
        self.name = name
        anchorPoint = .zero
        gel.anchorPoint = .zero
        gel.actions = ["position": NSNull(), "bounds": NSNull()]
        gel.isOpaque = false
        gel.framebufferOnly = true
        gel.pixelFormat = .bgra8Unorm
        gel.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        gel.maximumDrawableCount = 3
        gel.presentsWithTransaction = true
        gel.device = InkGel.metal?.device
        addSublayer(gel)
        setScale(scale)
    }

    override init(layer: Any) {
        super.init(layer: layer)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func setScale(_ scale: CGFloat) {
        guard scale != contentsScale else { return }
        contentsScale = scale
        gel.contentsScale = scale
        if let shown {
            show(shown.shapes.map { $0.offsetBy(dx: gel.frame.minX, dy: gel.frame.minY) }, drifting: shown.drifting, within: clip, redraw: true, moving: false)
        }
    }

    /// Where the gel may reach, in this layer's coordinates.
    private var clip: CGRect?

    /// Draws `shapes`, in this layer's coordinates, unless they are drawn already, cut to `within` when
    /// it is given. Shapes that only moved together move the drawing, which then waits for the clock to
    /// light it from the pointer's new place. `moving` says the shapes changed with something else on
    /// screen, as an outline does with a zoom's step or a drag, so a draw holds the clock off (`clockHold`).
    func show(_ shapes: [Shape], drifting: Bool, within: CGRect? = nil, moving: Bool) {
        show(shapes, drifting: drifting, within: within, redraw: false, moving: moving)
    }

    private func show(_ shapes: [Shape], drifting: Bool, within: CGRect?, redraw: Bool, moving: Bool) {
        clip = within
        let reach = Self.reach(of: shapes).map { within.map($0.intersection) ?? $0 }
        guard let reach, !reach.isEmpty else {
            shown = nil
            gel.isHidden = true
            return
        }
        // On a grid of `frameStep`, so a zoom or a drag changes the frame's size, and the textures it
        // takes, only now and then.
        let step = Self.frameStep
        let minX = (reach.minX / step).rounded(.down) * step, minY = (reach.minY / step).rounded(.down) * step
        let frame = CGRect(x: minX, y: minY, width: ((reach.maxX - minX) / step).rounded(.up) * step,
                           height: ((reach.maxY - minY) / step).rounded(.up) * step)
        let local = shapes.map { $0.offsetBy(dx: -frame.minX, dy: -frame.minY) }
        let same = !redraw && shown?.shapes == local && shown?.drifting == drifting && gel.frame.size == frame.size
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
            needsGel = true
            InkClock.shared.wake()
            return
        }
        shown = (local, drifting)
        vertices = nil
        // The new shape and its frame reach the screen in the same transaction, as live ink's do.
        if moving { movedAt = CACurrentMediaTime() }
        drawNow()
    }

    private static let frameStep: CGFloat = 32

    /// The box `shapes` and their light fill, in the coordinates they are given in, or nil for no shapes.
    static func reach(of shapes: [Shape]) -> CGRect? {
        let margin = Settings.shared.data.ui.inkGelGlowRadius + 2
        return shapes.map { $0.rect.insetBy(dx: -($0.rod ?? 0) - margin, dy: -($0.rod ?? 0) - margin) }
            .reduce(nil) { $0?.union($1) ?? $1 }
    }

    /// When `show` last drew shapes that changed with something else on screen.
    private var movedAt: CFTimeInterval = -.infinity
    /// How long the clock leaves the gel alone after `show` drew shapes that changed with something else
    /// on screen. With both drawing during a zoom, the outline often showed another step than the picture's
    /// (`docs/pin-zoom-jitter-2026-12-06.md`). A redraw the clock asks for meanwhile, such as for a
    /// pointer move, waits for the hold to end. Other draws leave the clock lighting the gel each frame,
    /// so the light follows a pointer that moves on as an outline comes or goes.
    private static let clockHold: CFTimeInterval = 0.3

    private func drawNow() {
        guard let frame = draw(time: InkClock.shared.time, from: "show") else { return }
        frame.commands.commit()
        frame.commands.waitUntilScheduled()
        frame.drawable.present()
    }

    /// When a draw last logged what it missed, and how many misses it left out since, so a stall
    /// writes one line a second.
    private static var lastMiss: (at: CFTimeInterval, unlogged: Int) = (-.infinity, 0)

    private func logMissedDraw(_ missing: String, from caller: String) {
        let now = CACurrentMediaTime()
        guard now - Self.lastMiss.at >= 1 else {
            Self.lastMiss.unlogged += 1
            return
        }
        Log.write("[gel] \(name ?? "pin gel") \(caller) draw got \(missing), frame \(gel.frame), \(Self.lastMiss.unlogged) more unlogged")
        Self.lastMiss = (now, 0)
    }

    // MARK: GelLayer

    var readsScreen: Bool { false }
    var keepsDrifting: Bool { shown?.drifting == true && isVisible }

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
        vertices = nil
        needsGel = true
    }

    func backdropChanged() {}

    func encode(at now: CFTimeInterval, time: CFTimeInterval) -> (commands: MTLCommandBuffer, drawable: CAMetalDrawable)? {
        guard now - movedAt >= Self.clockHold else {
            // At motion 0 the clock rests once no layer needs the gel, and nothing else draws it again.
            needsGel = true
            return nil
        }
        return draw(time: time, from: "clock")
    }

    private func draw(time: CFTimeInterval, from caller: String) -> (commands: MTLCommandBuffer, drawable: CAMetalDrawable)? {
        guard let metal = InkGel.metal, let shown, !gel.isHidden, gel.bounds.width > 0, gel.bounds.height > 0 else { return nil }
        needsGel = false
        let ui = Settings.shared.data.ui
        let scale = contentsScale
        let size = CGSize(width: (gel.bounds.width * scale).rounded(), height: (gel.bounds.height * scale).rounded())
        if gel.drawableSize != size { gel.drawableSize = size }
        if vertices == nil { build(shown.shapes, margin: ui.inkGelGlowRadius + 2, device: metal.device) }
        let width = Int(size.width), height = Int(size.height)
        if targets.map({ $0.field.width != width || $0.field.height != height }) ?? true {
            targets = InkGel.targets(width: width, height: height, device: metal.device)
        }
        guard let vertices, let targets else { return nil }
        let asked = CACurrentMediaTime()
        guard let drawable = gel.nextDrawable() else {
            logMissedDraw("no drawable after \(Int((CACurrentMediaTime() - asked) * 1000)) ms", from: caller)
            return nil
        }
        guard let commands = metal.queue.makeCommandBuffer() else {
            logMissedDraw("no command buffer", from: caller)
            return nil
        }
        var uniforms = InkGel.uniforms(ui, size: size, scale: scale, time: time, override: nil, deepness: 0)
        uniforms.headMore = SIMD4(0, Float(max(ui.pinGelBevel, 0.1) * scale), Float(min(max(ui.pinGelShade, 0), 1)),
                                  Float(min(max(ui.pinGelEdge, 0), 1)))
        if let place = onScreen() {
            let mouse = LiveInkTap.pointer
            uniforms.pointer = SIMD4(Float((mouse.x - place.minX) * scale), Float((StateReport.primaryHeight - mouse.y - place.minY) * scale),
                                     Float(ui.inkGelPointerHeight * scale), Float(ui.inkGelPointerLight))
            uniforms.offset = SIMD4(0, 0, Float(place.minX * scale), Float(place.minY * scale))
        }
        guard InkGel.encode([(vertices, 0, vertexCount)], uniforms: uniforms, targets: targets, into: drawable, commands: commands,
                            palette: palette) else { return nil }
        return (commands, drawable)
    }

    /// The gel's frame on the screen, in global top-left points.
    private func onScreen() -> CGRect? {
        guard let view = host, let viewLayer = view.layer, let window = view.window else { return nil }
        // A view's layer runs as the view does, so the rect is in the view's coordinates.
        let inView = gel.convert(gel.bounds, to: viewLayer)
        return StateReport.flipped(window.convertToScreen(view.convert(inView, to: nil)))
    }

    /// Lays `shapes` out in px as triangles over the pixels their light reaches: a box's whole rect, a
    /// rod's band along each side, each `margin` pt wider. A vertex is 10 floats (`GelVertex`): its
    /// place, the box's centre, its half size, its corners' radius, its tint (`BoxTint`), the rod's
    /// half width or the dome's radius negated, and kind 2. Each colour goes in the palette once, light
    /// and then deep, the deep one the tint's own or `ui.pinGelDeep` of the light one.
    private func build(_ shapes: [Shape], margin: CGFloat, device: MTLDevice) {
        let scale = contentsScale
        let share = CGFloat(min(max(Settings.shared.data.ui.pinGelDeep, 0), 1))
        var colours: [(light: SRGB, deep: SRGB?)] = []
        var out: [Float] = []
        for shape in shapes {
            let colour = colours.firstIndex(where: { $0.light == shape.tint.color && $0.deep == shape.tint.deep }) ?? {
                guard colours.count < Self.colours else { return Self.colours - 1 }
                colours.append((shape.tint.color, shape.tint.deep))
                return colours.count - 1
            }()
            let depth = Int((min(max(shape.tint.deepness, 0), 1) * 63).rounded())
            let tint = (shape.sharp.map { $0.rawValue + 1 } ?? 0) + colour * 8 + depth * 64
            let rect = shape.rect
            let centre = CGPoint(x: rect.midX * scale, y: rect.midY * scale)
            let half = CGSize(width: rect.width / 2 * scale, height: rect.height / 2 * scale)
            let radius = min(shape.radius, rect.width / 2, rect.height / 2) * scale
            let rodOrDome = shape.rod.map { $0 / 2 * scale } ?? -max(shape.dome, 0) * scale
            let tail: [Float] = [Float(centre.x), Float(centre.y), Float(half.width), Float(half.height), Float(radius),
                                 Float(tint), Float(rodOrDome), 2]
            func quad(_ r: CGRect) {
                let r = CGRect(x: r.minX * scale, y: r.minY * scale, width: r.width * scale, height: r.height * scale)
                for p in [CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.maxX, y: r.minY), CGPoint(x: r.minX, y: r.maxY),
                          CGPoint(x: r.maxX, y: r.minY), CGPoint(x: r.maxX, y: r.maxY), CGPoint(x: r.minX, y: r.maxY)] {
                    out += [Float(p.x), Float(p.y)] + tail
                }
            }
            guard let width = shape.rod else {
                quad(rect.insetBy(dx: -margin, dy: -margin))
                continue
            }
            // A band reaches past the rod by the margin, and in past a rounded corner's curve.
            let band = width / 2 + margin + shape.radius
            let outer = rect.insetBy(dx: -band, dy: -band)
            quad(CGRect(x: outer.minX, y: outer.minY, width: outer.width, height: 2 * band))
            quad(CGRect(x: outer.minX, y: outer.maxY - 2 * band, width: outer.width, height: 2 * band))
            quad(CGRect(x: outer.minX, y: outer.minY + 2 * band, width: 2 * band, height: max(outer.height - 4 * band, 0)))
            quad(CGRect(x: outer.maxX - 2 * band, y: outer.minY + 2 * band, width: 2 * band, height: max(outer.height - 4 * band, 0)))
        }
        palette = colours.flatMap { pair -> [SIMD4<Float>] in
            let c = pair.light, d = pair.deep ?? SRGB(red: c.red * share, green: c.green * share, blue: c.blue * share)
            return [SIMD4(Float(c.red), Float(c.green), Float(c.blue), 1), SIMD4(Float(d.red), Float(d.green), Float(d.blue), 1)]
        }
        vertexCount = out.count / 10
        vertices = out.isEmpty ? nil : device.makeBuffer(bytes: out, length: out.count * MemoryLayout<Float>.stride)
    }
}
