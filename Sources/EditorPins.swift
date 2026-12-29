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
    /// The view whose window the gel is lit in.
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
            if oldValue == nil { edges.forget() }
        }
    }
    /// What the glass of the pins bends, and nothing until it is given a picture, as over a live app.
    let behind = PinBackdrop()
    /// Called when the screen was read again, for pins on the live screen (`LivePinLayer`).
    var screenRead: (() -> Void)? { didSet { gel.screenRead = screenRead } }
    /// Whether a numbered pin blooms as it first shows, as a new one does.
    var bloomsNumbered = false
    private let clipped: Bool
    /// Called after each step of an edge's fade, once the editor's gel has drawn it.
    var edgesStepped: (() -> Void)?
    /// The areas' outlines and handles, a surface of their own under the teardrops, so a rod running
    /// along a teardrop's edge passes under it rather than joining it.
    private let areaGel: PinGel
    private let gel: PinGel
    /// The thinking light in the teardrops, over their gel and under what they wear. Only a live pin has one (`LivePinLayer`).
    private(set) var light: LivePinLight?
    private var drops: [Pin.ID: PinLayer] = [:]
    private var clusters: [[Pin.ID]: PinLayer] = [:]
    /// The white squares in the middle of an area pin's corner handles.
    private let handleCores = CAShapeLayer()
    let areas = CALayer()
    /// Hides the areas' outlines and handles under each selected teardrop's ring, its gap included, so the
    /// gap stays clear all round and an outline ends at the ring.
    let underRings = CAShapeLayer()
    private var scale: CGFloat = 2
    private(set) var shown: Shown?
    /// Each shape's tint when last shown. A shape in the same colours keeps its edge until the other one
    /// stands out more by `PinStyle.gelDeepMargin`, so a zoom, which changes the picture under a
    /// teardrop, cannot flip it back and forth. A new picture or new colours judge it afresh.
    private var shownTints: [TintedShape: PinGel.Tint] = [:]
    /// Each shape's edge as it shows, on its way to the one `shownTints` gives.
    private let edges = PinEdgeFades<TintedShape>()
    /// The areas' outlines and handles last shown, in the view's coordinates.
    private(set) var outlines: [PinGel.Shape] = []
    private var shownTeardrops: [Pin.ID: (shape: PinTeardrop, tint: PinGel.Tint)] = [:]
    /// The new pins last shown, and those still blooming out of their tips, each with the
    /// share of its size it has grown to.
    private var newPins: Set<Pin.ID> = []
    private var blooms: [Pin.ID: Tween] = [:]
    /// The pins that give off more light and are higher, and those a hand moves.
    let raises = PinRises.toPointer(), holds = PinRises.inHand()
    /// The comment offer's teardrop, by the box it is on: the share of a pin's size it has grown to, and
    /// the share it is growing toward.
    private var offerGrowth: (box: Mark.ID, share: Tween, toward: CGFloat)?

    /// What takes one tint: a pin's teardrop, outline and handles together, a cluster, a ring, the offer.
    private enum TintedShape: Hashable {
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
            self?.bloomed()
            self?.edgesStepped?()
        }
        behind.onStep = { [weak self] in self?.bloomed() }
        for rises in [raises, holds] { rises.onStep = { [weak self] in self?.bloomed() } }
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
        made.beneathChanged = { [weak self] in self?.bloomed() }
        if let shown { draw(shown, moving: false) }
        return made
    }

    /// A new pin showing for the first time, whether a drag or a press placed it,
    /// blooms out of its tip from `ui.pinBloomFrom` of its size over `ui.pinBloomDuration`.
    /// `marks` are those a pin may lie on.
    func show(_ what: Shown, over marks: PinBackdrop.Marks? = nil) {
        behind.lie(over: marks, hasPins: !what.placement.drops.isEmpty || !what.placement.clusters.isEmpty || what.offer != nil)
        guard what != shown else { return }
        let moving = shown.map(what.moved(since:)) ?? false
        bloomNewPins(in: what.placement)
        growOffer(what.offer, style: what.markStyle.pin)
        raises.raise(what.raised)
        holds.raise(what.held)
        draw(what, moving: moving)
    }

    /// Makes one picture of those the pins' next steps draw into, so the first of a run makes none.
    func makeSpare() { _ = areaGel.makeSpare() || gel.makeSpare() || light?.makeSpare() == true }

    /// The offer blooms in as a new pin does, to `PinStyle.offerSize` of a pin's size, grows to a whole
    /// pin under the pointer and back when it leaves, on the bloom's spring.
    private func growOffer(_ offer: EditorCore.CommentOffer?, style: PinStyle) {
        guard let offer else {
            offerGrowth?.share.stop()
            offerGrowth = nil
            return
        }
        let ui = Settings.shared.motionUI
        let toward = offer.hovered ? 1 : min(max(style.offerSize, 0), 1)
        if let growth = offerGrowth, growth.box == offer.box {
            guard growth.toward != toward else { return }
            offerGrowth?.toward = toward
            growth.share.animate(to: toward, duration: ui.pinBloomDuration)
            return
        }
        offerGrowth?.share.stop()
        let share = Tween(initial: toward * CGFloat(min(max(ui.pinBloomFrom, 0), 1)), ticks: .inkClock) { [weak self] _ in self?.bloomed() }
        offerGrowth = (offer.box, share, toward)
        share.animate(to: toward, duration: ui.pinBloomDuration)
    }

    private func bloomNewPins(in placement: PinPlacement) {
        let new = Set(placement.drops.filter { $0.number == 0 || bloomsNumbered }.map(\.id))
        for id in Array(blooms.keys) where !new.contains(id) { blooms.removeValue(forKey: id)?.stop() }
        let ui = Settings.shared.motionUI
        let from = CGFloat(min(max(ui.pinBloomFrom, 0), 1))
        for id in new.subtracting(newPins) where ui.pinBloomDuration > 0 && from < 1 {
            let bloom = Tween(initial: from, ticks: .inkClock) { [weak self] _ in self?.bloomed() }
            blooms[id] = bloom
            bloom.animate(to: 1, duration: ui.pinBloomDuration)
        }
        newPins = new
    }

    /// A bloom's or an edge's fade's step, drawn in one transaction with the teardrop's face. It leaves the clock
    /// lighting the gel, since nothing else on screen moves with it, and the clock draws the same shapes.
    private func bloomed() {
        guard let shown else {
            edges.pause()
            return
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        draw(shown, moving: false)
        CATransaction.commit()
    }

    private func draw(_ what: Shown, moving: Bool) {
        shown = what
        func grown(_ id: Pin.ID) -> CGFloat { (blooms[id].map { min(max($0.value, 0), 1) } ?? 1) * what.size }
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
            return (drop, drawn, whole.square, height * min(grown(drop.id), 1))
        }
        // A pin's tint, judged under its teardrop's square, or its cluster's capsule, and along its area's outline, whether or not the outline shows.
        let squares = Dictionary(teardrops.map { ($0.0.id, $0.2.applying(toImage)) }) { first, _ in first }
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
        for (drop, teardrop, whole, _) in teardrops where what.selected.contains(drop.id) && what.handles?.pin.id != drop.id && grown(drop.id) > 0 {
            let ringOut = (style.gelRingGap + style.gelRing / 2) * grown(drop.id)
            let square = teardrop.square, radius = square.height / 2, tip = PinGel.Shape.tip(of: radius)
            let corner = PinGel.Corner(right: teardrop.tip.x > square.midX, bottom: teardrop.tip.y > square.midY)
            // The ring's outer edge: a rod's edge is its half width out from its box, as round as that at the tip too.
            let half = style.gelRing * grown(drop.id) / 2, outer = square.insetBy(dx: -ringOut - half, dy: -ringOut - half)
            let ring = PinHoverCard.outline(of: outer, radius: radius + ringOut + half, corner: corner, cornerRadius: tip + ringOut + half)
            rings = rings.map { $0.union(ring) } ?? ring
            ringShapes[drop.id] = PinGel.Shape(rect: square.insetBy(dx: -ringOut, dy: -ringOut), radius: radius + ringOut, sharp: corner,
                                               sharpRadius: tip + ringOut, rod: style.gelRing * grown(drop.id), tint: judged(.ring(drop.id)) {
                                                   ringTint(of: drop, over: whole, toImage: toImage, markStyle: what.markStyle, was: $0)
                                               }, isPlain: true)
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

        var faces: [CALayer] = []
        let kept = Set(teardrops.map(\.0.id))
        drops = drops.filter { kept.contains($0.key) }
        shownTeardrops = [:]
        func addTeardrops(inFront: Bool) {
            for (drop, teardrop, _, height) in teardrops where what.placement.front.contains(drop.id) == inFront {
                let tint = pinTint(drop.id, maker: drop.maker, resolved: drop.resolved, area: drop.area)
                shownTeardrops[drop.id] = (teardrop, tint)
                guard !what.covered.contains(drop.id), grown(drop.id) > 0 else { continue }
                let face = drops[drop.id] ?? PinLayer(scale: scale, body: false)
                var body = PinGel.Shape.body(of: teardrop, tint: tint, height: height)
                body.light = light(of: drop, in: what)
                shapes.append(body)
                // Over its pin's light, which would colour it.
                if let ring = ringShapes[drop.id] { shapes.append(ring) }
                face.show(teardrop, maker: drop.maker, resolved: drop.resolved, face: PinFace(drop.maker), answeringAgent: drop.answeringAgent,
                          pointScale: 1, markStyle: what.markStyle)
                drops[drop.id] = face
                faces.append(face.root)
            }
        }
        addTeardrops(inFront: false)
        let grouped = Set(what.placement.clusters.map(\.pins))
        clusters = clusters.filter { grouped.contains($0.key) }
        for cluster in what.placement.clusters {
            let face = clusters[cluster.pins] ?? PinLayer(scale: scale, body: false)
            let teardrop = PinTeardrop(label: cluster.label, agent: cluster.agent, orientation: cluster.orientation,
                                       frame: cluster.frame.applying(transform), style: style)
            shapes.append(.body(of: teardrop, tint: judged(.cluster(cluster.pins)) {
                                    .pin(cluster.maker, resolved: cluster.resolved, over: teardrop.square.applying(toImage), backdrop: backdrop,
                                         markStyle: what.markStyle, was: $0?.ground)
                                }, height: PinHeight.marker(style.elevation, resolved: cluster.resolved)))
            face.show(teardrop, maker: cluster.maker, resolved: cluster.resolved, pointScale: 1, markStyle: what.markStyle)
            clusters[cluster.pins] = face
            faces.append(face.root)
        }
        addTeardrops(inFront: true)

        let cores = CGMutablePath()
        if let handles = what.handles, case .area(let frame, _) = handles.pin.place {
            let tint = pinTint(handles.pin.id, maker: handles.pin.maker, resolved: handles.pin.isResolved, area: frame)
            let side = style.gelHandle, core = style.gelHandleCore, rounding = min(max(style.gelHandleRounding, 0), 0.5)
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
        let clip = clipped ? host?.bounds : nil
        let bent = behind.behind(toImage)
        // Glass that bends what is behind it is opaque, so the outlines under a teardrop are drawn again in it.
        let beneath = bent == nil ? [] : areaShapes.map(\.beneath)
        let toDraw = [(areaGel, areaShapes), (gel, beneath + shapes)].filter { gel, shapes in
            gel.behind = bent
            return gel.place(shapes, within: clip, moving: moving)
        }
        let lit = light?.place(on: shapes, moving: moving) ?? []
        // The gel is lit from its place on the screen, which it has only under its parent.
        let layers = [areas, gel] + [light?.root].compactMap { $0 } + faces
        if (layer.sublayers ?? []).map(ObjectIdentifier.init) != layers.map(ObjectIdentifier.init) { layer.sublayers = layers }
        PinGel.draw(toDraw.map(\.0) + lit)
        hideUnderRings(rings, of: areaShapes)
    }

    /// Pin `id`'s teardrop as the editor last placed it, in the view's coordinates, and its gel's tint,
    /// drawn or covered by its card.
    func teardrop(of id: Pin.ID) -> (shape: PinTeardrop, tint: PinGel.Tint)? { shownTeardrops[id] }
}
