import AppKit
import QuartzCore

/// The pins as the editor shows them, in the editor's coordinates, at one size on screen whatever the
/// zoom (`PinPlacement`), from the bottom up: the outline of each area that is hovered, selected, being
/// placed or open as a gel rod, with a lone selected area pin's corner handles as squares of its gel,
/// then their white cores, both masked out inside each selected teardrop's ring, then every teardrop and
/// cluster in gel (`PinGel`) with a ring of gel round each selected teardrop, then what each
/// teardrop wears (`PinLayer`).
@MainActor
final class EditorPins {
    /// The editor puts this between the picture and the overlay.
    let layer = CALayer()
    /// The view whose window the gel is shown in.
    weak var host: NSView? {
        didSet {
            areaGel.host = host
            gel.host = host
            light?.setHost(host)
        }
    }
    /// The picture's brightness, in image px, which a pin's edge follows.
    var backdrop: LivePacket.Luminance? {
        didSet {
            shown = nil
            shownTints = [:]
            // An edge chosen with no picture was never seen against content, so the first picture's edges show at once.
            if oldValue == nil, !fadesFirstEdges { edges.forget() }
        }
    }
    /// What the glass of the pins bends, and nothing until it is given a picture, as over a live app.
    let behind = PinBackdrop()
    /// Called when the screen was read again, for pins on the live screen (`LivePinLayer`).
    var screenRead: (() -> Void)? { didSet { gel.screenRead = screenRead } }
    /// Whether a numbered pin blooms as it first shows, as a new one does.
    var bloomsNumbered = false
    private let clipped: Bool
    /// What the pins are cut to instead of the host's bounds, in this layer's coordinates.
    var within: CGRect?
    /// Whether the first picture's edges fade in too, as in a flight that began before its picture was decoded.
    var fadesFirstEdges = false
    /// Called after each step of an edge's fade, once the editor's gel has drawn it.
    var edgesStepped: (() -> Void)?
    /// The areas' outlines and handles, a surface of their own under the teardrops, so a rod running
    /// along a teardrop's edge passes under it rather than joining it.
    let areaGel: PinGel
    let gel: PinGel
    private(set) lazy var warmth = PinWarmth { [weak self] in self?.drawUnseen() }
    /// Whether each marker is drawn once at its whole size and scaled about its tip, as in a flight that changes their size.
    var scalesMarkers = false {
        didSet { if scalesMarkers != oldValue { shown = nil } }
    }
    var markersDrawn: [(face: PinLayer, glass: PinGel.Shape, growth: CGFloat)] = []
    /// The thinking light in the teardrops, over their gel and under what they wear. Only a live pin has one (`LivePinLayer`).
    private(set) var light: LivePinLight?
    var drops: [Pin.ID: PinLayer] = [:]
    private var clusters: [[Pin.ID]: PinLayer] = [:]
    /// The white squares in the middle of an area pin's corner handles.
    private let handleCores = CAShapeLayer()
    let areas = CALayer()
    /// Hides the areas' outlines and handles under each selected teardrop's ring, its gap included, so the
    /// gap stays clear all round and an outline ends at the ring.
    let underRings = CAShapeLayer()
    private(set) var scale: CGFloat = 2
    var shown: Shown?
    /// Each shape's tint when last shown. A shape in the same colours keeps its edge until the other one
    /// stands out more by `PinStyle.gelDeepMargin`, so a zoom, which changes the picture under a
    /// teardrop, cannot flip it back and forth. A new picture or new colours judge it afresh.
    var shownTints: [TintedShape: PinGel.Tint] = [:]
    /// Each shape's edge as it shows, on its way to the one `shownTints` gives.
    let edges = PinEdgeFades<TintedShape>()
    /// The areas' outlines and handles last shown, in the view's coordinates.
    private(set) var outlines: [PinGel.Shape] = []
    private var shownTeardrops: [Pin.ID: (shape: PinTeardrop, tint: PinGel.Tint)] = [:]
    private let blooms = PinBlooms()
    /// The pins that give off more light and are higher, and those a hand moves.
    let raises = PinRises.toPointer(), holds = PinRises.inHand()
    /// The comment offer's teardrop, by the box it is on: the share of a pin's size it has grown to, and
    /// the share it is growing toward.
    var offerGrowth: (box: Mark.ID, share: Tween, toward: CGFloat)?

    /// What takes one tint: a pin's teardrop, outline and handles together, a cluster, a ring, the offer.
    enum TintedShape: Hashable {
        case pin(Pin.ID), cluster([Pin.ID]), ring(Pin.ID), offer
    }

    init(clipped: Bool = true) {
        self.clipped = clipped
        areaGel = PinGel(scale: 2, name: "areas")
        gel = PinGel(scale: 2, name: "teardrops")
        handleCores.shadowColor = CGColor(gray: 0, alpha: 1)
        handleCores.shadowOffset = .zero
        underRings.actions = ["path": NSNull(), "bounds": NSNull(), "position": NSNull()]
        areas.anchorPoint = .zero
        areas.sublayers = [areaGel, handleCores]
        edges.onStep = { [weak self] in
            self?.hasFaded = true
            self?.stepped()
        }
        behind.onStep = { [weak self] in self?.stepped() }
        blooms.onStep = { [weak self] in self?.stepped() }
        for rises in [raises, holds] { rises.onStep = { [weak self] in self?.stepped() } }
    }

    func setScale(_ scale: CGFloat) {
        self.scale = scale
        handleCores.contentsScale = scale
        underRings.contentsScale = scale
        for face in Array(drops.values) + Array(clusters.values) { face.setScale(scale) }
        areaGel.setScale(scale)
        gel.setScale(scale)
        light?.setScale(scale)
    }

    /// The thinking light, made when it is first asked for.
    func lit() -> LivePinLight {
        if let light { return light }
        let made = LivePinLight(scale: scale, host: host)
        light = made
        made.beneathChanged = { [weak self] in self?.stepped() }
        if let shown { draw(shown, moving: false) }
        return made
    }

    /// A new pin showing for the first time, whether a drag or a press placed it, blooms out of its tip.
    /// `marks` are those a pin may lie on. `moving` says the picture moves with the pins, as in a flight.
    func show(_ what: Shown, over marks: PinBackdrop.Marks? = nil, moving: Bool = false) {
        behind.lie(over: marks, hasPins: !what.placement.drops.isEmpty || !what.placement.clusters.isEmpty || what.offer != nil)
        guard what != shown, !scaleOnly(to: what) else { return }
        let moving = moving || shown.map(what.moved(since:)) ?? false
        blooms.show(Set(what.placement.drops.filter { $0.number == 0 || bloomsNumbered }.map(\.id)))
        growOffer(what.offer, style: what.markStyle.pin)
        raises.raise(what.raised)
        holds.raise(what.held)
        draw(what, moving: moving)
        shownIn = InkClock.shared.refreshes
    }

    /// The refresh of live ink's clock in which `show` last drew, and whether an edge has faded since `edgesStepped`.
    private var shownIn = -1, hasFaded = false

    /// Draws a step of a bloom, a rise or a fade: all that step in one refresh together.
    func stepped() {
        guard InkClock.shared.isTicking else { return drawStep() }
        InkClock.shared.afterTickers(self) { [weak self] in self?.drawStepUnlessShown() }
    }

    /// While a hand moves a pin, `show` draws in every refresh, with the last step in it, so the step's own drawing waits.
    private func drawStepUnlessShown() {
        guard shownIn < InkClock.shared.refreshes - 1 else {
            InkClock.shared.afterTickers(self) { [weak self] in self?.drawStepUnlessShown() }
            return tellFaded()
        }
        drawStep()
    }

    private func tellFaded() {
        if hasFaded { edgesStepped?() }
        hasFaded = false
    }

    /// Nothing else on screen moves with it, so it does not hold the clock off.
    func drawStep() {
        guard let shown else {
            edges.pause()
            return
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        draw(shown, moving: false)
        CATransaction.commit()
        tellFaded()
    }

    private func draw(_ what: Shown, moving: Bool) {
        shown = what
        let sizeDrawn = scalesMarkers ? 1 : what.size
        func grown(_ id: Pin.ID) -> CGFloat { blooms.share(of: id) * sizeDrawn }
        let transform = what.transform, zoom = transform.a, style = what.markStyle.pin
        let toImage = transform.inverted()
        var tints: [TintedShape: PinGel.Tint] = [:], drawn: [TintedShape: PinGel.Tint] = [:]
        let now = CACurrentMediaTime()
        func judged(_ shape: TintedShape, _ make: (PinGel.Tint?) -> PinGel.Tint) -> PinGel.Tint {
            if let done = drawn[shape] { return done }
            let held = shownTints[shape]
            var tint = make(held)
            if let held, held.color != tint.color { tint = make(nil) }
            tints[shape] = tint
            let shown = edges.shown(tint, on: shape, at: now)
            drawn[shape] = shown
            return shown
        }

        // A blooming teardrop takes the tint of the picture under its whole size, so its edge does not flip as it grows.
        let teardrops = what.placement.drops.map { drop in
            let tip = drop.tip.applying(transform), side = what.placement.side * zoom
            let whole = PinTeardrop(number: drop.number, agent: drop.agent, tip: tip, orientation: drop.orientation, side: side, style: style)
            let height = height(of: drop, in: what), size = grown(drop.id) * PinHeight.size(at: height, elevation: style.elevation)
            let drawn = size == 1 ? whole
                : PinTeardrop(number: drop.number, agent: drop.agent, tip: tip, orientation: drop.orientation, side: side * size, style: style)
            return (drop: drop, drawn: drawn, whole: whole, size: size, height: height * min(grown(drop.id), 1))
        }
        // A pin's tint, judged under its teardrop's square, or its cluster's capsule, and along its area's outline, whether or not the outline shows.
        let squares = Dictionary(teardrops.map { ($0.drop.id, $0.whole.square.applying(toImage)) }) { first, _ in first }
            .merging(what.placement.clusters.flatMap { cluster in cluster.pins.map { ($0, cluster.frame) } }) { drop, _ in drop }
        func pinTint(_ id: Pin.ID, maker: PinMaker, resolved: Bool, area: CGRect?) -> PinGel.Tint {
            judged(.pin(id)) {
                .pin(maker, resolved: resolved, over: squares[id] ?? area ?? .null, along: area.map { PinGel.Tint.strips(along: $0, width: style.gelOutline / zoom) } ?? [],
                     backdrop: backdrop, markStyle: what.markStyle, was: $0?.ground)
            }
        }

        var areaShapes: [PinGel.Shape] = [], shapes: [PinGel.Shape] = []
        for pin in what.outlined {
            guard case .area(let frame, _) = pin.place, grown(pin.id) > 0 else { continue }
            areaShapes.append(.outline(frame.applying(transform), width: style.gelOutline * grown(pin.id), corner: style.gelOutlineCorner,
                                       tint: pinTint(pin.id, maker: pin.maker, resolved: pin.isResolved, area: frame),
                                       height: PinHeight.outline(style.elevation) * min(grown(pin.id), 1)))
        }
        var rings: CGPath?, ringShapes: [Pin.ID: PinGel.Shape] = [:]
        // A box's corner handles already say it is selected, so its pin has no ring.
        for (drop, teardrop, whole, _, _) in teardrops where what.showsRing(round: drop.id) && grown(drop.id) > 0 {
            let ringOut = (style.gelRingGap + style.gelRing / 2) * grown(drop.id)
            let square = teardrop.square, radius = square.height / 2, tip = PinGel.Shape.tip(of: radius)
            let corner = PinGel.Corner(right: teardrop.tip.x > square.midX, bottom: teardrop.tip.y > square.midY)
            let ring = PinGel.Shape(rect: square.insetBy(dx: -ringOut, dy: -ringOut), radius: radius + ringOut, sharp: corner, sharpRadius: tip + ringOut,
                                    rod: style.gelRing * grown(drop.id), tint: judged(.ring(drop.id)) {
                                        ringTint(of: drop, over: whole.square, toImage: toImage, markStyle: what.markStyle, was: $0)
                                    }, isPlain: true)
            ringShapes[drop.id] = ring
            if let edge = ring.outline { rings = rings?.union(edge) ?? edge }
        }

        // Hollow at rest, and the gel of a whole pin under the pointer.
        if let offer = what.offer, let share = offerGrowth.map({ min(max($0.share.value, 0), 1) }), share > 0 {
            let tip = offer.tip.applying(transform), side = what.placement.side * zoom * share
            let teardrop = PinTeardrop(number: 0, agent: false, tip: tip, orientation: offer.orientation, side: side, style: style)
            let tint = judged(.offer) {
                .pin(.person, resolved: false, over: offer.whole, backdrop: backdrop, markStyle: what.markStyle, was: $0?.ground)
            }
            let body = PinGel.Shape.body(of: teardrop, tint: tint, height: style.elevation * share)
            if offer.hovered {
                shapes.append(body)
            } else {
                let rod = min(style.gelOutline, side / 4)
                shapes.append(PinGel.Shape(rect: body.rect.insetBy(dx: rod / 2, dy: rod / 2), radius: body.radius - rod / 2, sharp: body.sharp,
                                           sharpRadius: rod / 2, rod: rod, tint: tint, height: PinHeight.outline(style.elevation)))
            }
        }

        var faces: PinLayer.Stack = [], covered: [PinGel.Shape] = []
        let kept = Set(teardrops.map(\.drop.id))
        drops = drops.filter { kept.contains($0.key) }
        shownTeardrops = [:]
        func addTeardrops(inFront: Bool) {
            for (drop, teardrop, whole, size, height) in teardrops where what.placement.front.contains(drop.id) == inFront {
                let tint = pinTint(drop.id, maker: drop.maker, resolved: drop.resolved, area: drop.area)
                shownTeardrops[drop.id] = (teardrop, tint)
                guard grown(drop.id) > 0 else { continue }
                var body = PinGel.Shape.body(of: teardrop, tint: tint, height: height)
                body.light = light(of: drop, in: what)
                guard !what.covered.contains(drop.id) else { covered.append(body); continue }
                let face = drops[drop.id] ?? PinLayer(scale: scale, body: false)
                shapes.append(body)
                // Over its pin's light, which would colour it.
                if let ring = ringShapes[drop.id] { shapes.append(ring) }
                face.show(whole, maker: drop.maker, resolved: drop.resolved, face: PinFace(drop.maker), answeringAgent: drop.answeringAgent,
                          pointScale: 1, markStyle: what.markStyle)
                face.growth = size
                drops[drop.id] = face
                faces.append((face, ringShapes[drop.id] ?? body))
            }
        }
        addTeardrops(inFront: false)
        let grouped = Set(what.placement.clusters.map(\.pins))
        clusters = clusters.filter { grouped.contains($0.key) }
        for cluster in what.placement.clusters {
            let face = clusters[cluster.pins] ?? PinLayer(scale: scale, body: false)
            let frame = cluster.frame.applying(transform), tip = cluster.tip.applying(transform)
            let whole = PinTeardrop(label: cluster.label, agent: cluster.agent, orientation: cluster.orientation, frame: frame, style: style)
            let toSize = CGAffineTransform(translationX: tip.x, y: tip.y).scaledBy(x: sizeDrawn, y: sizeDrawn).translatedBy(x: -tip.x, y: -tip.y)
            let teardrop = sizeDrawn == 1 ? whole
                : PinTeardrop(label: cluster.label, agent: cluster.agent, orientation: cluster.orientation, frame: frame.applying(toSize), style: style)
            let tint = judged(.cluster(cluster.pins)) {
                .pin(cluster.maker, resolved: cluster.resolved, over: whole.square.applying(toImage), backdrop: backdrop, markStyle: what.markStyle,
                     was: $0?.ground)
            }
            let body = PinGel.Shape.body(of: teardrop, tint: tint, height: PinHeight.marker(style.elevation, resolved: cluster.resolved) * min(sizeDrawn, 1))
            shapes.append(body)
            face.show(whole, maker: cluster.maker, resolved: cluster.resolved, pointScale: 1, markStyle: what.markStyle)
            face.growth = sizeDrawn
            clusters[cluster.pins] = face
            faces.append((face, body))
        }
        addTeardrops(inFront: true)
        if !scalesMarkers { PinLayer.hideCovered(faces) }
        // Alone on the picture, a teardrop keeps its glass under its card, so a press draws at once.
        gel.isHidden = shapes.isEmpty && !covered.isEmpty
        if gel.isHidden { shapes = covered }

        let cores = CGMutablePath()
        for handles in what.handles {
            guard case .area(let frame, _) = handles.pin.place else { continue }
            let tint = pinTint(handles.pin.id, maker: handles.pin.maker, resolved: handles.pin.isResolved, area: frame)
            let side = style.gelHandle * sizeDrawn, core = style.gelHandleCore * sizeDrawn, rounding = min(max(style.gelHandleRounding, 0), 0.5)
            // The tip marks its own corner, where a press still resizes the area (`areaPinHandles`), so that corner has no square.
            for corner in handles.corners where corner != handles.pin.tip {
                let corner = corner.applying(transform)
                let square = CGRect(x: corner.x - side / 2, y: corner.y - side / 2, width: side, height: side)
                areaShapes.append(PinGel.Shape(rect: square, radius: side / 2, rounding: side * rounding, tint: tint, height: PinHeight.handle(style.elevation)))
                guard core > 0 else { continue }
                let middle = CGRect(x: corner.x - core / 2, y: corner.y - core / 2, width: core, height: core)
                cores.addRoundedRect(in: middle, cornerWidth: core * rounding, cornerHeight: core * rounding)
            }
        }
        handleCores.path = cores
        handleCores.fillColor = style.gelHandleCoreColor.cgColor
        handleCores.shadowRadius = style.gelHandleCoreShadowRadius
        handleCores.shadowOpacity = Float(min(max(style.gelHandleCoreShadow, 0), 1))

        shownTints = tints
        outlines = areaShapes
        edges.drawn()
        let clip = within ?? (clipped ? host?.bounds : nil)
        let bent = behind.behind(toImage)
        // Glass that bends what is behind it is opaque, so the outlines under a teardrop are drawn again in it.
        let beneath = bent == nil ? [] : areaShapes.map(\.beneath)
        gel.markers = scalesMarkers ? markers(faces, of: shapes.count, in: what) : []
        let toDraw = [(areaGel, areaShapes), (gel, beneath + shapes)].filter { gel, shapes in
            gel.behind = bent
            return gel.place(shapes, within: clip, moving: moving)
        }
        let lit = light?.place(on: shapes, moving: moving) ?? []
        let layers = [areas, gel] + [light?.root].compactMap { $0 } + faces.map(\.face.root)
        if (layer.sublayers ?? []).map(ObjectIdentifier.init) != layers.map(ObjectIdentifier.init) { layer.sublayers = layers }
        PinGel.draw(toDraw.map(\.0) + lit)
        if scalesMarkers { scaleMarkers(faces, to: what.size) } else { hideUnderRings(rings, of: areaShapes) }
    }

    /// Pin `id`'s teardrop as the editor last placed it, in the view's coordinates, and its gel's tint,
    /// drawn or covered by its card.
    func teardrop(of id: Pin.ID) -> (shape: PinTeardrop, tint: PinGel.Tint)? { shownTeardrops[id] }
}
