import QuartzCore

/// The pins going from the editor to a flight, from one flight to another, and from a flight to the editor.
extension EditorPins {
    /// Goes on from the edges and the heights `other` shows, so the same pins look the same as they change hands.
    func goOn(from other: EditorPins) {
        backdrop = other.backdrop
        shownTints = other.shownTints
        takeEdges(of: other)
        drops = other.drops.mapValues { face in
            let next = PinLayer(scale: scale, body: false)
            next.takeNumber(of: face)
            return next
        }
        raises.goOn(from: other.raises)
        holds.goOn(from: other.holds)
        if let offer = other.offerGrowth {
            let share = Tween(initial: offer.share.value, ticks: .inkClock) { [weak self] _ in self?.stepped() }
            offerGrowth = (offer.box, share, offer.toward)
            share.animate(to: offer.toward, duration: Settings.shared.motionUI.pinBloomDuration)
        }
    }

    /// Goes on with the fades of `other`'s edges.
    func takeEdges(of other: EditorPins) {
        edges.goOn(from: other.edges)
        drawStep()
    }

    /// Shows `what` by scaling the markers, if only their size is new.
    func scaleOnly(to what: Shown) -> Bool {
        guard scalesMarkers, var next = shown else { return false }
        next.size = what.size
        guard next == what else { return false }
        shown = what
        scaleMarkers(to: what.size)
        return true
    }

    /// The gel's `count` shapes by the marker they belong to: the offer's, if it shows, then those of `faces`.
    func markers(_ faces: PinLayer.Stack, of count: Int, in what: Shown) -> [PinGel.Marker] {
        let worn = faces.map { PinGel.Marker(shapes: $0.glass.markerShapes, tip: $0.face.tip) }
        guard let offer = what.offer, count > worn.reduce(0, { $0 + $1.shapes }) else { return worn }
        return [PinGel.Marker(shapes: 1, tip: offer.tip.applying(what.transform))] + worn
    }

    /// Shows the markers just drawn at `size` times their size.
    func scaleMarkers(_ faces: PinLayer.Stack, to size: CGFloat) {
        markersDrawn = faces.map { ($0.face, $0.glass, $0.face.growth) }
        scaleMarkers(to: size)
    }

    private func scaleMarkers(to size: CGFloat) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        var rings: CGPath?
        let faces: PinLayer.Stack = markersDrawn.map { face, glass, growth in
            face.growth = growth * size
            let glass = glass.scaled(by: size, about: face.tip)
            if glass.isPlain, let edge = glass.outline { rings = rings?.union(edge) ?? edge }
            return (face, glass)
        }
        PinLayer.hideCovered(faces)
        gel.scaleMarkers(to: size)
        hideUnderRings(rings, of: outlines)
    }
}

private extension PinGel.Shape {
    func scaled(by scale: CGFloat, about point: CGPoint) -> PinGel.Shape {
        var scaled = offsetBy(dx: -point.x, dy: -point.y).scaled(by: scale).offsetBy(dx: point.x, dy: point.y)
        scaled.rod = rod.map { $0 * scale }
        return scaled
    }
}

extension PinGel.Shape {
    /// How many shapes the marker has that this is the outermost one of: a ring lies round its pin's body.
    var markerShapes: Int { isPlain ? 2 : 1 }
}
