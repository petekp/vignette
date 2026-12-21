import QuartzCore

/// The light that fills a pending mark while the pen is held still (`LiveInkHold`): it starts where
/// the pen lifted and runs back along the ink to where the pen landed, over the mark's share of the
/// wait, with a brighter front leading it. With motion off the whole mark brightens evenly over the
/// wait instead.
final class HoldFillBand: CALayer {
    /// How it looks, from the tweaks: its opacity, its width in points and its glow's radius.
    struct Look: Equatable {
        var brightness: CGFloat
        var width: CGFloat
        var glow: CGFloat

        init(_ ui: UITweaks) {
            brightness = CGFloat(ui.liveInkHoldFillBrightness)
            width = CGFloat(ui.inkGelWidth * ui.liveInkHoldFillWidth)
            glow = CGFloat(ui.liveInkHoldFillGlow)
        }
    }

    private let body = CAShapeLayer()
    private let front = CAShapeLayer()
    /// Its opacity once it has filled the line.
    private let full: Float
    /// It is fading out, and goes once it has.
    private(set) var isLeaving = false

    /// Fills along `path`, which runs the way the pen drew it, from `begin`, in media time, for
    /// `duration`. With `even`, the whole line brightens over that time.
    init(along path: CGPath, look: Look, scale: CGFloat, begin: CFTimeInterval, duration: CFTimeInterval, even: Bool) {
        full = Float(look.brightness)
        super.init()
        anchorPoint = .zero
        contentsScale = scale
        shadowColor = CGColor(gray: 1, alpha: 1)
        shadowOffset = .zero
        shadowRadius = look.glow
        shadowOpacity = 0.9
        opacity = Float(look.brightness)
        for (stroke, width, alpha) in [(body, look.width * 0.55, 0.6), (front, look.width * 0.9, 0.9)] {
            stroke.anchorPoint = .zero
            stroke.contentsScale = scale
            stroke.path = path
            stroke.fillColor = nil
            stroke.strokeColor = CGColor(gray: 1, alpha: alpha)
            stroke.lineWidth = max(width, 0.5)
            stroke.lineCap = .round
            stroke.lineJoin = .round
            addSublayer(stroke)
        }
        let start = convertTime(begin, from: nil)
        guard !even else {
            front.isHidden = true
            let brighten = CABasicAnimation(keyPath: "opacity")
            brighten.fromValue = 0
            brighten.toValue = look.brightness
            brighten.beginTime = start
            brighten.duration = max(duration, 0.01)
            brighten.fillMode = .backwards
            add(brighten, forKey: "fill")
            return
        }
        // Core Animation clamps the ends to the line, so the front grows in at the lift and stays a
        // front's length long after.
        let share = Self.frontLength / max(path.length, 1)
        body.strokeStart = 0
        front.strokeStart = 0
        front.strokeEnd = share
        front.opacity = 0
        let fill = { (key: String, from: CGFloat, to: CGFloat) in
            let run = CABasicAnimation(keyPath: key)
            run.fromValue = from
            run.toValue = to
            run.beginTime = start
            run.duration = max(duration, 0.01)
            run.fillMode = .backwards
            return run
        }
        body.add(fill("strokeStart", 1, 0), forKey: "fill")
        front.add(fill("strokeStart", 1, 0), forKey: "fill")
        front.add(fill("strokeEnd", 1 + share, share), forKey: "fill end")
        // The front leaves once it has reached the line's start, as the fill goes on to the next mark.
        let lit = CAKeyframeAnimation(keyPath: "opacity")
        lit.values = [1, 1, 0]
        let fade = Self.frontFade
        lit.keyTimes = [0, NSNumber(value: duration / (duration + fade)), 1]
        lit.beginTime = start
        lit.duration = duration + fade
        lit.fillMode = .backwards
        front.add(lit, forKey: "fill light")
    }

    override init(layer: Any) {
        full = (layer as? HoldFillBand)?.full ?? 1
        super.init(layer: layer)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    /// The pen went down again: the light fades out where it has reached, over `fade`.
    func takeBack(over fade: CFTimeInterval) {
        hold()
        leave(from: presentation()?.opacity ?? opacity, through: [], over: fade)
    }

    /// The ink joined its note: the light runs on to the line's start over `finishing`, which is 0
    /// when it is there already, then fades over `fade`.
    func commit(finishing: CFTimeInterval, fade: CFTimeInterval) {
        let shown = presentation()?.opacity ?? opacity
        let reached = body.presentation()?.strokeStart ?? body.strokeStart
        hold()
        front.opacity = 0
        if finishing > 0, reached > 0 {
            let run = CABasicAnimation(keyPath: "strokeStart")
            run.fromValue = reached
            run.toValue = 0
            run.duration = finishing
            body.add(run, forKey: "finish")
        }
        body.strokeStart = 0
        leave(from: shown, through: finishing > 0 ? [full] : [], over: fade, after: finishing)
    }

    /// Stops every animation where it shows now.
    private func hold() {
        for layer in [body, front] {
            if let shown = layer.presentation() {
                layer.strokeStart = shown.strokeStart
                layer.strokeEnd = shown.strokeEnd
                layer.opacity = shown.opacity
            }
            layer.removeAllAnimations()
        }
        if let shown = presentation() { opacity = shown.opacity }
        removeAllAnimations()
    }

    /// Fades out from `from`, by way of `through` after `after`, over `fade`, and goes.
    private func leave(from: Float, through: [Float], over fade: CFTimeInterval, after: CFTimeInterval = 0) {
        isLeaving = true
        let total = after + fade
        guard total > 0 else { removeFromSuperlayer(); return }
        let values = [from] + through + [0]
        let out = CAKeyframeAnimation(keyPath: "opacity")
        out.values = values
        out.keyTimes = through.isEmpty ? [0, 1] : [0, NSNumber(value: after / total), 1]
        out.duration = total
        opacity = 0
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        CATransaction.setCompletionBlock { [weak self] in self?.removeFromSuperlayer() }
        add(out, forKey: "leave")
        CATransaction.commit()
    }

    /// The front's length along the line, in points.
    private static let frontLength: CGFloat = 26
    /// How long the front takes to go once it has reached the line's start.
    private static let frontFade: CFTimeInterval = 0.15
}

extension LiveMarksLayer {
    /// Fills each of `times`' marks this layer draws: from when its fill begins, in media time, for
    /// how long it runs. A mark filling already starts again.
    func fillHeld(_ times: [Mark.ID: (begin: CFTimeInterval, duration: CFTimeInterval)], look: HoldFillBand.Look, even: Bool) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (id, time) in times {
            guard let record = drawn[id], let path = record.ink?.centreLine else { continue }
            for band in heldFills(in: record) { band.removeFromSuperlayer() }
            let band = HoldFillBand(along: path, look: look, scale: contentsScale, begin: time.begin, duration: time.duration, even: even)
            record.previewed.addSublayer(band)
        }
        CATransaction.commit()
    }

    /// The pen went down: every fill fades where it has reached.
    func takeBackHeldFills(fade: CFTimeInterval) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for record in drawn.values { heldFills(in: record).forEach { $0.takeBack(over: fade) } }
        CATransaction.commit()
    }

    /// The pending ink joined its note: every fill finishes, over `finishing`, and fades.
    func commitHeldFills(finishing: CFTimeInterval, fade: CFTimeInterval) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for record in drawn.values { heldFills(in: record).forEach { $0.commit(finishing: finishing, fade: fade) } }
        CATransaction.commit()
    }

    private func heldFills(in record: Drawn) -> [HoldFillBand] {
        record.previewed.sublayers?.compactMap { $0 as? HoldFillBand }.filter { !$0.isLeaving } ?? []
    }
}
