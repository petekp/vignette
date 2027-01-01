import AppKit
import SwiftUI

/// How the picture of the setup window flies into the menu bar icon, and what the icon does as it arrives.
extension MenuBarIntro {
    /// Where the picture is over time. It goes into the icon, so it accelerates the whole way and
    /// arrives at speed, as a thing pulled in does, and the icon's pop is the impact. The path bows
    /// as every card flight does (`FlightCurve`). The picture keeps most of its size while it crosses
    /// the screen, so the eye can follow it, and collapses to the highlight's height over the last
    /// stretch.
    struct FlightPath {
        let start: NSRect, end: NSRect
        let duration: Double
        let curve: FlightCurve
        let endScale: CGFloat
        /// When the picture starts handing over to the glow behind the icon: the last fifth of
        /// the way.
        let handover: Double
        var arrival: Double { duration }

        /// The timing curve's control points: it starts at rest and ends at one and a half times
        /// its mean speed. Faster, the picture was gone a frame after it reached the bar.
        private static let lift = CGPoint(x: 0.45, y: 0), pull = CGPoint(x: 0.7, y: 0.55)

        init(from start: NSRect, to end: NSRect, duration: Double, curve: FlightCurve) {
            self.start = start
            self.end = end
            self.duration = duration
            self.curve = curve
            endScale = end.height / start.height
            // The progress curve rises the whole way, so halving finds when it passes 0.8.
            var low = 0.0, high = 1.0
            for _ in 0..<30 {
                let mid = (low + high) / 2
                if Self.ease(mid) < 0.8 { low = mid } else { high = mid }
            }
            handover = high * duration
        }

        func progress(at time: Double) -> CGFloat {
            CGFloat(Self.ease(min(1, max(0, time / duration))))
        }

        /// The cubic Bézier with control points `lift` and `pull`: the fraction of the way at fraction `x` of
        /// the time. Its x rises with its parameter, so halving finds the parameter.
        private static func ease(_ x: Double) -> Double {
            func cubic(_ a: CGFloat, _ b: CGFloat, _ t: Double) -> Double {
                let a = Double(a), b = Double(b)
                return 3 * a * t * (1 - t) * (1 - t) + 3 * b * t * t * (1 - t) + t * t * t
            }
            var low = 0.0, high = 1.0
            for _ in 0..<30 {
                let mid = (low + high) / 2
                if cubic(lift.x, pull.x, mid) < x { low = mid } else { high = mid }
            }
            return cubic(lift.y, pull.y, (low + high) / 2)
        }

        /// The picture's centre, in layer coordinates (y up), and its scale, at `progress`.
        func placement(at progress: CGFloat) -> (center: CGPoint, scale: CGFloat) {
            // FlightCurve works with y down.
            let from = CGPoint(x: start.midX, y: -start.midY), to = CGPoint(x: end.midX, y: -end.midY)
            let point = CGPoint(x: from.x + (to.x - from.x) * progress, y: from.y + (to.y - from.y) * progress)
            let place = curve.placement(at: point, from: from, to: to)
            return (CGPoint(x: point.x + place.offset.width, y: -(point.y + place.offset.height)),
                    pow(endScale, progress * progress) * place.scale)
        }

        func width(at time: Double) -> CGFloat {
            start.width * placement(at: progress(at: time)).scale
        }
    }

    /// Flies the picture along `path`. On the way in it stops reading as a window: its shadow,
    /// outline and rim go as it nears the bar, and its corners round to the highlight's. It fades
    /// out over the last stretch, into the icon, while the glow comes up behind the icon in its place.
    func fly(_ card: CALayer, along path: FlightPath, from begin: CFTimeInterval, arrived: @escaping () -> Void) {
        guard let face = card.sublayers?.first(where: { $0.name == "face" }) else { return arrived() }
        let edges = card.sublayers?.filter { $0.name == "outline" || $0.name == "rim" } ?? []
        let steps = 90
        var positions: [NSValue] = [], scales: [CGFloat] = [], opacities: [CGFloat] = []
        var shadows: [CGFloat] = [], radii: [CGFloat] = [], windowLook: [CGFloat] = [], times: [Double] = []
        for i in 0...steps {
            let time = path.arrival * Double(i) / Double(steps)
            let progress = path.progress(at: time)
            let (center, scale) = path.placement(at: progress)
            positions.append(NSValue(point: center))
            scales.append(scale)
            opacities.append(1 - Self.ramp(progress, 0.8, 1))
            let window = 1 - Self.ramp(progress, 0.5, 0.85)
            shadows.append(CGFloat(card.shadowOpacity) * window)
            windowLook.append(window)
            // On screen the corner goes from the window's to the highlight's; the face is drawn
            // at the window's size and scaled, so its own radius is that divided by the scale.
            let onScreen = Self.windowCornerRadius * scale + (Self.highlightRadius - Self.windowCornerRadius * scale) * Self.ramp(progress, 0.6, 1)
            radii.append(onScreen / scale)
            times.append(time)
        }
        CATransaction.begin()
        CATransaction.setCompletionBlock(arrived)
        // Set without Core Animation's implicit animations, which would run beside the keyframes:
        // the implicit scale shrank the picture in place before the flight showed.
        CATransaction.setDisableActions(true)
        card.position = positions.last!.pointValue
        card.setValue(scales.last!, forKeyPath: "transform.scale")
        card.opacity = 0
        card.shadowOpacity = 0
        face.cornerRadius = radii.last!
        card.add(Self.keyframes("position", positions, at: times, from: begin, on: card), forKey: "position")
        card.add(Self.keyframes("transform.scale", scales, at: times, from: begin, on: card), forKey: "scale")
        card.add(Self.keyframes("opacity", opacities, at: times, from: begin, on: card), forKey: "opacity")
        card.add(Self.keyframes("shadowOpacity", shadows, at: times, from: begin, on: card), forKey: "shadow")
        face.add(Self.keyframes("cornerRadius", radii, at: times, from: begin, on: face), forKey: "corner")
        for edge in edges {
            // The outline sits outside the face, so its corners are wider by as much.
            let outset = (edge.bounds.width - card.bounds.width) / 2
            edge.cornerRadius = radii.last! + outset
            edge.opacity = 0
            edge.add(Self.keyframes("cornerRadius", radii.map { $0 + outset }, at: times, from: begin, on: edge), forKey: "corner")
            edge.add(Self.keyframes("opacity", windowLook, at: times, from: begin, on: edge), forKey: "opacity")
        }
        CATransaction.commit()
    }

    /// The menu bar's highlight shape behind the icon, the picture's last place. It comes up as
    /// the picture fades, from the picture's width out to the item's, then a light crosses it from
    /// left to right, and it fades. It is a view under the button, since a layer added to the button
    /// draws over the icon.
    static func glow(behind button: NSStatusBarButton, from width: CGFloat, at handover: CFTimeInterval,
                             arrival: CFTimeInterval, motion: Double) {
        guard let host = button.superview else { return }
        let view = NSView(frame: button.frame)
        view.wantsLayer = true
        host.addSubview(view, positioned: .below, relativeTo: button)
        guard let base = view.layer else { return view.removeFromSuperview() }
        let bounds = base.bounds

        let pill = CALayer()
        pill.frame = bounds
        pill.cornerRadius = highlightRadius
        pill.masksToBounds = true
        // The bar's own appearance: a light bar gets a dark highlight and a dark bar a light one.
        button.effectiveAppearance.performAsCurrentDrawingAppearance {
            pill.backgroundColor = NSColor.labelColor.withAlphaComponent(0.16).cgColor
        }
        pill.opacity = 0
        base.addSublayer(pill)

        let band = bounds.width * 0.8
        let sheen = CAGradientLayer()
        sheen.frame = CGRect(x: 0, y: 0, width: band, height: bounds.height)
        sheen.colors = [NSColor.white.withAlphaComponent(0).cgColor, NSColor.white.withAlphaComponent(0.55).cgColor,
                        NSColor.white.withAlphaComponent(0).cgColor]
        sheen.startPoint = CGPoint(x: 0, y: 0.35)
        sheen.endPoint = CGPoint(x: 1, y: 0.65)
        sheen.position = CGPoint(x: bounds.width + band / 2, y: bounds.midY)
        pill.addSublayer(sheen)

        let hold = arrival + 0.3 * motion, gone = arrival + 1.0 * motion
        let easeOut = CAMediaTimingFunction(name: .easeOut), easeInOut = CAMediaTimingFunction(name: .easeInEaseOut)
        CATransaction.begin()
        CATransaction.setCompletionBlock { view.removeFromSuperview() }
        pill.add(keyframes("opacity", [0, 1, 1, 0], at: [handover, arrival, hold, gone], from: 0, on: pill,
                           timing: [easeOut, CAMediaTimingFunction(name: .linear), easeInOut]), forKey: "opacity")
        pill.add(keyframes("bounds.size.width", [min(width, bounds.width), bounds.width], at: [handover, arrival + 0.12 * motion],
                           from: 0, on: pill, timing: [easeOut]), forKey: "width")
        sheen.add(keyframes("position.x", [-band / 2, bounds.width + band / 2], at: [arrival, arrival + 0.55 * motion],
                            from: 0, on: sheen, timing: [easeInOut]), forKey: "sweep")
        CATransaction.commit()
    }

    /// The icon is hit: it starts growing at once, peaks about a third larger and settles with a
    /// small bounce. The motion is a spring's answer to a push rather than to a jump in size.
    static func pop(_ button: NSStatusBarButton, about icon: NSRect, at time: CFTimeInterval, motion: Double) {
        button.wantsLayer = true
        guard let layer = button.layer else { return }
        let spring = Spring(duration: 0.45 * motion, bounce: 0.45)
        let total = spring.settlingDuration, steps = 60
        let samples = (0...steps).map { spring.value(target: 0.0, initialVelocity: 1.0, time: total * Double($0) / Double(steps)) }
        let peak = samples.max() ?? 1
        let center = CGPoint(x: icon.midX, y: icon.midY)
        let values = samples.map { NSValue(caTransform3D: CATransform3D.scale(1 + 0.3 * $0 / peak, about: center)) }
        let times = (0...steps).map { time + total * Double($0) / Double(steps) }
        layer.add(keyframes("transform", values, at: times, from: 0, on: layer), forKey: "pop")
    }

    /// 0 below `low`, 1 above `high`, and smooth in between.
    private static func ramp(_ value: CGFloat, _ low: CGFloat, _ high: CGFloat) -> CGFloat {
        let t = min(1, max(0, (value - low) / (high - low)))
        return t * t * (3 - 2 * t)
    }

    /// A keyframe animation at `times`, which are seconds on the media clock after `begin`. Every
    /// part of the intro is timed from one moment, so the hand-overs between them stay exact. It
    /// holds its first value until it starts; the layer's own value is its last.
    private static func keyframes(_ keyPath: String, _ values: [Any], at times: [Double], from begin: CFTimeInterval,
                                  on layer: CALayer, timing: [CAMediaTimingFunction]? = nil) -> CAKeyframeAnimation {
        let first = times.first ?? 0, total = max((times.last ?? 0) - first, 0.001)
        let animation = CAKeyframeAnimation(keyPath: keyPath)
        animation.values = values
        animation.keyTimes = times.map { NSNumber(value: ($0 - first) / total) }
        animation.timingFunctions = timing
        animation.beginTime = layer.convertTime(begin + first, from: nil)
        animation.duration = total
        animation.fillMode = .backwards
        return animation
    }
}

extension CATransform3D {
    /// AppKit anchors a view's layer at its corner, so a plain scale grows from there.
    static func scale(_ factor: CGFloat, about point: CGPoint) -> CATransform3D {
        let center = CATransform3DMakeTranslation(point.x, point.y, 0)
        return CATransform3DConcat(CATransform3DConcat(CATransform3DInvert(center), CATransform3DMakeScale(factor, factor, 1)), center)
    }
}
