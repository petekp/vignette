import AppKit
import QuartzCore

/// The pins as the editor shows them, in the editor's coordinates, at one size on screen whatever the
/// zoom (`PinPlacement`), from the bottom up: the outline of each area that is hovered, selected, being
/// placed or open as a gel rod, with a lone selected area pin's corner handles as squares of its gel,
/// then their white cores, both masked out inside each selected teardrop's ring, then every teardrop and
/// cluster in gel (`PinGel`) with a ring of neutral gel round each selected teardrop, then what each
/// teardrop wears (`PinLayer`).
@MainActor
final class EditorPins {
    /// The owner puts this between the picture and the overlay.
    let layer = CALayer()
    /// The editor, whose window the gel is lit in.
    weak var host: NSView? {
        didSet {
            areaGel.host = host
            gel.host = host
        }
    }
    /// The picture's brightness, in image px, which decides whether a pin's gel takes its deep edge.
    var backdrop: LivePacket.Luminance? {
        didSet {
            shown = nil
            shownTints = [:]
            // An edge chosen with no picture was never seen against content, so the first picture's edges show at once.
            if oldValue == nil { edges.forget() }
        }
    }
    /// Called after each step of an edge's fade, once the editor's gel has drawn it.
    var edgesStepped: (() -> Void)?
    /// The areas' outlines and handles, a surface of their own under the teardrops, so a rod running
    /// along a teardrop's edge passes under it rather than joining it.
    private let areaGel = PinGel(scale: 2, name: "areas", bordered: true)
    private let gel = PinGel(scale: 2, name: "teardrops", bordered: true)
    private var drops: [Pin.ID: PinLayer] = [:]
    private var clusters: [[Pin.ID]: PinLayer] = [:]
    /// The white squares in the middle of an area pin's corner handles.
    private let handleCores = CAShapeLayer()
    /// The area gel and the handles' white squares, under one mask.
    private let areas = CALayer()
    /// Hides the areas' outlines and handles under each selected teardrop's ring, its gap included, so the
    /// gap stays clear all round and an outline ends at the ring.
    private let underRings = CAShapeLayer()
    private var scale: CGFloat = 2
    private var shown: Shown?
    /// Each shape's tint when last shown. A shape in the same colours keeps its edge until the other one
    /// stands out more by `PinStyle.gelDeepMargin`, so a zoom, which changes the picture under a
    /// teardrop, cannot flip it back and forth. A new picture or new colours judge it afresh.
    private var shownTints: [TintedShape: PinGel.Tint] = [:]
    /// Each shape's edge as it shows, on its way to the one `shownTints` gives.
    private let edges = PinEdgeFades<TintedShape>()
    private var shownTeardrops: [Pin.ID: (shape: PinTeardrop, tint: PinGel.Tint)] = [:]
    /// The new pins, numbered 0, last shown, and those still blooming out of their tips, each with the
    /// share of its size it has grown to.
    private var newPins: Set<Pin.ID> = []
    private var blooms: [Pin.ID: Tween] = [:]
    /// The comment offer's teardrop, by the box it is on: the share of a pin's size it has grown to, and
    /// the share it is growing toward.
    private var offerGrowth: (box: Mark.ID, share: Tween, toward: CGFloat)?

    /// What takes one tint: a pin's teardrop, outline and handles together, a cluster, a ring, the offer.
    private enum TintedShape: Hashable {
        case pin(Pin.ID), cluster([Pin.ID]), ring(Pin.ID), offer
    }

    struct Shown: Equatable {
        let placement: PinPlacement
        /// The pins whose area's outline shows, and those whose gel keeps drifting, as an open pin's does.
        let outlined: [Pin]
        let drifting: Set<Pin.ID>
        let selected: Set<Pin.ID>
        let handles: EditorCore.PinCorners?
        let markStyle: MarkStyle
        let transform: CGAffineTransform
        /// The pins whose hover card covers their teardrop and draws it itself, which the editor leaves out.
        var covered: Set<Pin.ID> = []
        /// The teardrop a box just drawn offers to become a comment with.
        var offer: EditorCore.CommentOffer?

        /// Whether the picture moved since `earlier`, as in a zoom's step, or a pin both show is in another
        /// place, as in a drag or a nudge.
        func moved(since earlier: Shown) -> Bool {
            guard transform == earlier.transform else { return true }
            let tips = Dictionary(earlier.placement.drops.map { ($0.id, $0.tip) }) { first, _ in first }
            var places = Dictionary(earlier.outlined.map { ($0.id, $0.place) }) { first, _ in first }
            if let pin = earlier.handles?.pin { places[pin.id] = pin.place }
            let areas = outlined + (handles.map { [$0.pin] } ?? [])
            return placement.drops.contains { drop in tips[drop.id].map { $0 != drop.tip } ?? false }
                || areas.contains { pin in places[pin.id].map { $0 != pin.place } ?? false }
        }
    }

    init() {
        handleCores.shadowColor = CGColor(gray: 0, alpha: 1)
        handleCores.shadowOffset = .zero
        underRings.actions = ["path": NSNull(), "bounds": NSNull(), "position": NSNull()]
        areas.anchorPoint = .zero
        areas.sublayers = [areaGel, handleCores]
        edges.onStep = { [weak self] in
            self?.bloomed()
            self?.edgesStepped?()
        }
    }

    func setScale(_ scale: CGFloat) {
        self.scale = scale
        handleCores.contentsScale = scale
        underRings.contentsScale = scale
        for face in Array(drops.values) + Array(clusters.values) { face.setScale(scale) }
        areaGel.setScale(scale)
        gel.setScale(scale)
    }

    /// Shows `what`, unless it is shown already. A new pin showing for the first time, whether a drag or a
    /// press placed it, blooms out of its tip from `ui.pinBloomFrom` of its size over `ui.pinBloomDuration`.
    func show(_ what: Shown) {
        guard what != shown else { return }
        let moving = shown.map(what.moved(since:)) ?? false
        bloomNewPins(in: what.placement)
        growOffer(what.offer, style: what.markStyle.pin)
        draw(what, moving: moving)
    }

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
        let new = Set(placement.drops.filter { $0.number == 0 }.map(\.id))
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
        func grown(_ id: Pin.ID) -> CGFloat { blooms[id].map { min(max($0.value, 0), 1) } ?? 1 }
        let transform = what.transform, zoom = transform.a, style = what.markStyle.pin
        let toImage = transform.inverted()
        var tints: [TintedShape: PinGel.Tint] = [:], drawn: [TintedShape: PinGel.Tint] = [:]
        let now = CACurrentMediaTime()
        func judged(_ shape: TintedShape, _ make: (Bool?) -> PinGel.Tint) -> PinGel.Tint {
            if let done = drawn[shape] { return done }
            let held = shownTints[shape]
            var tint = make(held?.isDeep)
            if let held, held.color != tint.color || held.deep != tint.deep { tint = make(nil) }
            tints[shape] = tint
            let shown = edges.shown(tint, on: shape, at: now)
            drawn[shape] = shown
            return shown
        }

        // A blooming teardrop takes the tint of the picture under its whole size, so its edge does not flip as it grows.
        let teardrops = what.placement.drops.map { drop in
            let tip = drop.tip.applying(transform), side = what.placement.side * zoom
            let whole = PinTeardrop(number: drop.number, agent: drop.agent, tip: tip, orientation: drop.orientation, side: side, style: style)
            let drawn = grown(drop.id) < 1
                ? PinTeardrop(number: drop.number, agent: drop.agent, tip: tip, orientation: drop.orientation, side: side * grown(drop.id), style: style)
                : whole
            return (drop, drawn, whole.square)
        }
        // A pin's tint, judged under its teardrop's square, or its cluster's capsule, and along its area's outline, whether or not the outline shows.
        let squares = Dictionary(teardrops.map { ($0.0.id, $0.2.applying(toImage)) }) { first, _ in first }
            .merging(what.placement.clusters.flatMap { cluster in cluster.pins.map { ($0, cluster.frame) } }) { drop, _ in drop }
        func pinTint(_ id: Pin.ID, maker: PinMaker, resolved: Bool, area: CGRect?) -> PinGel.Tint {
            judged(.pin(id)) {
                .pin(maker, resolved: resolved, over: squares[id] ?? area ?? .null, along: area.map { PinGel.Tint.strips(along: $0, width: style.gelRod / zoom) } ?? [],
                     backdrop: backdrop, markStyle: what.markStyle, wasDeep: $0)
            }
        }

        var areaShapes: [PinGel.Shape] = [], shapes: [PinGel.Shape] = []
        for pin in what.outlined {
            guard case .area(let frame, _) = pin.place, grown(pin.id) > 0 else { continue }
            areaShapes.append(.outline(frame.applying(transform), width: style.gelRod * grown(pin.id),
                                       tint: pinTint(pin.id, maker: pin.maker, resolved: pin.isResolved, area: frame)))
        }
        var rings: CGPath?
        for (drop, teardrop, whole) in teardrops where what.selected.contains(drop.id) && grown(drop.id) > 0 {
            let ringOut = (style.gelRingGap + style.gelRing / 2) * grown(drop.id)
            let body = PinGel.Shape.body(of: teardrop, dome: 0, tint: PinGel.Tint(color: style.gelRingColor, deepness: 0))
            // The ring's outer edge: a rod's edge is its half width out from its box, round even past the square tip.
            let half = style.gelRing * grown(drop.id) / 2, outer = body.rect.insetBy(dx: -ringOut - half, dy: -ringOut - half)
            let ring = body.sharp.map { PinHoverCard.outline(of: outer, radius: body.radius + ringOut + half, corner: $0, cornerRadius: half) }
                ?? CGPath(roundedRect: outer, cornerWidth: body.radius + ringOut + half, cornerHeight: body.radius + ringOut + half, transform: nil)
            rings = rings.map { $0.union(ring) } ?? ring
            shapes.append(PinGel.Shape(rect: body.rect.insetBy(dx: -ringOut, dy: -ringOut), radius: body.radius + ringOut, sharp: body.sharp,
                                       rod: style.gelRing * grown(drop.id), tint: judged(.ring(drop.id)) {
                                           ringTint(of: drop, over: whole, toImage: toImage, markStyle: what.markStyle, wasDeep: $0)
                                       }, bordered: false))
        }

        // Hollow at rest, and the gel of a whole pin under the pointer.
        if let offer = what.offer, let share = offerGrowth.map({ min(max($0.share.value, 0), 1) }), share > 0 {
            let tip = offer.tip.applying(transform), side = what.placement.side * zoom * share
            let teardrop = PinTeardrop(number: 0, agent: false, tip: tip, orientation: offer.orientation, side: side, style: style)
            let tint = judged(.offer) {
                .pin(.person, resolved: false, over: offer.whole, backdrop: backdrop, markStyle: what.markStyle, wasDeep: $0)
            }
            let body = PinGel.Shape.body(of: teardrop, dome: teardrop.square.height / 2 * style.gelDome, tint: tint)
            if offer.hovered {
                shapes.append(body)
            } else {
                let rod = min(style.gelRod, side / 4)
                shapes.append(PinGel.Shape(rect: body.rect.insetBy(dx: rod / 2, dy: rod / 2), radius: body.radius - rod / 2, sharp: body.sharp,
                                           rod: rod, tint: tint))
            }
        }

        var faces: [CALayer] = []
        let kept = Set(teardrops.map(\.0.id))
        drops = drops.filter { kept.contains($0.key) }
        shownTeardrops = [:]
        for (drop, teardrop, whole) in teardrops {
            let tint = pinTint(drop.id, maker: drop.maker, resolved: drop.resolved, area: drop.area)
            shownTeardrops[drop.id] = (teardrop, tint)
            guard !what.covered.contains(drop.id), grown(drop.id) > 0 else { continue }
            let face = drops[drop.id] ?? PinLayer(scale: scale, body: false)
            var body = PinGel.Shape.body(of: teardrop, dome: teardrop.square.height / 2 * style.gelDome, tint: tint)
            body.bordered = !what.selected.contains(drop.id)
            shapes.append(body)
            face.show(teardrop, maker: drop.maker, resolved: drop.resolved, face: PinFace(drop.maker), answeringAgent: drop.answeringAgent,
                      pointScale: 1, markStyle: what.markStyle)
            drops[drop.id] = face
            faces.append(face.root)
        }
        let grouped = Set(what.placement.clusters.map(\.pins))
        clusters = clusters.filter { grouped.contains($0.key) }
        for cluster in what.placement.clusters {
            let face = clusters[cluster.pins] ?? PinLayer(scale: scale, body: false)
            let teardrop = PinTeardrop(label: cluster.label, agent: cluster.agent, orientation: cluster.orientation,
                                       frame: cluster.frame.applying(transform), style: style)
            shapes.append(.body(of: teardrop, dome: teardrop.square.height / 2 * style.gelDome,
                                tint: judged(.cluster(cluster.pins)) {
                                    .pin(cluster.maker, resolved: cluster.resolved, over: teardrop.square.applying(toImage), backdrop: backdrop,
                                         markStyle: what.markStyle, wasDeep: $0)
                                }))
            face.show(teardrop, maker: cluster.maker, resolved: cluster.resolved, pointScale: 1, markStyle: what.markStyle)
            clusters[cluster.pins] = face
            faces.append(face.root)
        }

        let cores = CGMutablePath()
        if let handles = what.handles, case .area(let frame, _) = handles.pin.place {
            let tint = pinTint(handles.pin.id, maker: handles.pin.maker, resolved: handles.pin.isResolved, area: frame)
            let side = style.gelHandle, core = style.gelHandleCore, rounding = min(max(style.gelHandleRounding, 0), 0.5)
            // The tip marks its own corner, where a press still resizes the area (`areaPinHandles`), so that corner has no square.
            for corner in handles.corners where corner != handles.pin.tip {
                let corner = corner.applying(transform)
                let square = CGRect(x: corner.x - side / 2, y: corner.y - side / 2, width: side, height: side)
                areaShapes.append(PinGel.Shape(rect: square, radius: side * rounding, sharp: nil, rod: nil,
                                               dome: side / 2 * style.gelDome, tint: tint))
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
        edges.drawn()
        let drifting = !what.drifting.isEmpty
        areaGel.show(areaShapes, drifting: drifting, within: host?.bounds, moving: moving)
        hideUnderRings(rings, of: areaShapes)
        gel.show(shapes, drifting: drifting, within: host?.bounds, moving: moving)
        let layers = [areas, gel] + faces
        if (layer.sublayers ?? []).map(ObjectIdentifier.init) != layers.map(ObjectIdentifier.init) { layer.sublayers = layers }
    }

    /// Masks the areas' gel and handles by `rings`, in this layer's coordinates, over the light of `areaShapes`,
    /// or lifts the mask when no ring is over them, so they draw without one.
    private func hideUnderRings(_ rings: CGPath?, of areaShapes: [PinGel.Shape]) {
        guard let rings, let reach = PinGel.reach(of: areaShapes), rings.boundingBoxOfPath.intersects(reach) else {
            areas.mask = nil
            return
        }
        underRings.frame = reach
        var toMask = CGAffineTransform(translationX: -reach.minX, y: -reach.minY)
        underRings.path = rings.copy(using: &toMask).map { CGPath(rect: CGRect(origin: .zero, size: reach.size), transform: nil).subtracting($0) }
        if areas.mask !== underRings { areas.mask = underRings }
    }

    /// Pin `id`'s teardrop as the editor last placed it, in the view's coordinates, and its gel's tint,
    /// drawn or covered by its card.
    func teardrop(of id: Pin.ID) -> (shape: PinTeardrop, tint: PinGel.Tint)? { shownTeardrops[id] }

    /// A selected pin's ring over `rect` of the editor: its deep colour (`PinShading.ringDeepColor`) where that
    /// stands out more from the picture there, and its own, white, elsewhere, so it stands apart from every
    /// pin's colour on both.
    private func ringTint(of drop: PinPlacement.Drop, over rect: CGRect, toImage: CGAffineTransform, markStyle: MarkStyle,
                          wasDeep: Bool?) -> PinGel.Tint {
        let style = markStyle.pin
        let deep = PinShading.ringDeepColor(of: drop.maker, resolved: drop.resolved, markStyle: markStyle)
        let deepness = PinGel.Tint.deepness(of: style.gelRingColor, deep: deep, over: rect.applying(toImage), backdrop: backdrop,
                                            wasDeep: wasDeep, margin: style.gelDeepMargin)
        return PinGel.Tint(color: style.gelRingColor, deepness: deepness, deep: deep)
    }
}
