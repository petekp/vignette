import AppKit
import QuartzCore

extension LiveMarksLayer {
    /// What is waiting for its answer carries the thinking light: a pin is lit from inside
    /// (`LivePinLight`), a short band of light runs along each stroke of ink, and a sheen crosses a
    /// note a third of a beat later, so the marks read as being worked on. Each keeps time with
    /// `thinkingEpoch`, so marks that start at different moments move together. With motion off the
    /// pin or the ink brightens and holds. The light fades in and out; one fading out has opacity 0
    /// and counts as gone, so a band of brightness 0 is never laid.
    func think(_ record: Drawn, _ on: Bool, markStyle: MarkStyle) {
        let fade = Self.thinkingFade * Settings.shared.motionScale
        if let pin = record.pin { return pin.think(on, fade: fade) }
        let lit = { (layer: CALayer) in (layer is ThinkingBand || layer is NoteSheen) && layer.opacity > 0 }
        let shown = record.previewed.sublayers?.first(where: lit) ?? record.note?.sublayers?.first(where: lit)
        let ui = Settings.shared.data.ui
        let lineWidth = record.ink == nil ? markStyle.strokeWidth : CGFloat(ui.inkGelWidth)
        let look = ThinkingBand.Look(ui, lineWidth: lineWidth)
        let bandIsDark = record.note == nil && look.brightness <= 0
        guard on, !bandIsDark, let mark = record.mark else {
            guard let shown else { return }
            let from = shown.presentation()?.opacity ?? shown.opacity
            shown.opacity = 0
            guard fade > 0 else { shown.removeFromSuperlayer(); return }
            CATransaction.begin()
            CATransaction.setCompletionBlock { shown.removeFromSuperlayer() }
            let out = CABasicAnimation(keyPath: "opacity")
            out.fromValue = from
            out.toValue = 0
            out.duration = fade
            shown.add(out, forKey: "fade")
            CATransaction.commit()
            return
        }
        // A band whose tweaks changed is laid again in its place. It keeps time with the epoch, so
        // the new one is where the old one was.
        let restyled = (shown as? ThinkingBand).map { $0.look != look } ?? false
        guard shown == nil || restyled else { return }
        let still = Settings.shared.motionScale == 0
        let light: CALayer
        if let note = record.note {
            light = NoteSheen(over: note, still: still)
            note.addSublayer(light)
        } else if let path = record.ink?.centreLine ?? mark.shape(pointScale: 1, markStyle: markStyle)?.stroked {
            let loops = switch mark.geometry {
            case .ellipse, .rectangle: true
            case .arrow, .text: false
            }
            light = ThinkingBand(along: path, loops: loops, look: look, scale: scale, still: still)
            record.previewed.addSublayer(light)
        } else {
            return
        }
        if restyled {
            shown?.removeFromSuperlayer()
            return
        }
        guard fade > 0 else { return }
        let fadeIn = CABasicAnimation(keyPath: "opacity")
        fadeIn.fromValue = 0
        fadeIn.duration = fade
        light.add(fadeIn, forKey: "fade")
    }

    /// When the first thinking light began, which every one counts from, how long one
    /// takes to cross its mark or go round its pin, and how long the light takes to come and go at full motion.
    nonisolated static let thinkingEpoch = CACurrentMediaTime()
    nonisolated static let thinkingPeriod: CFTimeInterval = 1.15
    static let thinkingFade: CFTimeInterval = 0.2

    /// Done: the mark turns green, the note of the ask, or its last shape when it has none, raises a
    /// small green check, and then the mark leaves. Dismissed: it leaves at once. The layers stay at
    /// the end state, invisible, until the mark is removed (`finishDuration`).
    func finish(_ record: Drawn, _ how: Finish, check: Bool, markStyle: MarkStyle, textStyle: TextStyle) {
        let motion = Settings.shared.motionScale
        let now = record.previewed.convertTime(CACurrentMediaTime(), from: nil)
        // A reply's popover stays while the marks it answered turn green, and leaves with them.
        if let popover = record.mark.flatMap({ popovers[$0.id] }) {
            let leave = Self.popoverLeave(how)
            return popover.close(after: leave.after, fade: leave.fade)
        }
        // A focus has nothing to turn green.
        guard motion > 0, let mark = record.mark, record.focus == nil else {
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = 1
            fade.toValue = 0
            fade.duration = Self.doneFade
            record.previewed.opacity = 0
            record.previewed.add(fade, forKey: "done")
            return
        }
        let hold = how == .done ? Self.doneHold * motion : 0, away = Self.doneAway * motion
        if how == .done { celebrate(record, mark: mark, check: check, markStyle: markStyle, textStyle: textStyle, now: now, hold: hold) }
        leave(record, now: now, hold: hold, away: away)
    }

    /// Turns the mark green, as a copy drawn over it and faded in, and with `check`, raises the check.
    private func celebrate(_ record: Drawn, mark: Mark, check: Bool, markStyle: MarkStyle, textStyle: TextStyle,
                           now: CFTimeInterval, hold: CFTimeInterval) {
        let motion = Settings.shared.motionScale
        var green = markStyle
        green.personColor = Self.doneColor
        green.agentColor = Self.doneColor
        let twin: CALayer
        if record.note != nil {
            let copy = NoteLayer(scale: scale)
            copy.show(mark, textStyle: textStyle, markStyle: green)
            twin = copy
        } else if let pin = record.pin {
            twin = pin.twin(in: Self.doneColor, markStyle: markStyle)
        } else if let ink = record.ink {
            twin = ink.twin(in: green)
        } else {
            let copy = ShapeMarkLayer(scale: scale)
            copy.show(mark, pointScale: 1, markStyle: green)
            twin = copy.root
        }
        record.previewed.addSublayer(twin)
        let tint = CABasicAnimation(keyPath: "opacity")
        tint.fromValue = 0
        tint.toValue = 1
        tint.beginTime = now
        tint.duration = 0.14 * motion
        tint.fillMode = .backwards
        tint.timingFunction = CAMediaTimingFunction(name: .easeOut)
        twin.add(tint, forKey: "tint")
        if check, let top = Self.topCentre(of: mark, textStyle: textStyle, markStyle: markStyle) {
            let k = markStyle.pin.side / Self.checkPinSide
            let size = Self.checkSize * k
            let badge = Self.check(rising: CGPoint(x: top.x, y: top.y + size * 0.8), to: CGPoint(x: top.x, y: top.y - 6 * k - size / 2),
                                   size: size, markStyle: markStyle, now: now + 0.12 * motion, leaving: now + hold - 0.08 * motion, motion: motion)
            // Under the mark, so it rises from behind it.
            record.previewed.insertSublayer(badge, at: 0)
        }
    }

    /// A note shrinks and fades, a pin fades, and a shape un-draws along its path and fades, after `hold`.
    private func leave(_ record: Drawn, now: CFTimeInterval, hold: CFTimeInterval, away: CFTimeInterval) {
        if record.note != nil {
            let shrink = CABasicAnimation(keyPath: "transform.scale")
            shrink.fromValue = 1
            shrink.toValue = 0.85
            shrink.beginTime = now + hold
            shrink.duration = away
            shrink.fillMode = .forwards
            shrink.isRemovedOnCompletion = false
            shrink.timingFunction = CAMediaTimingFunction(name: .easeIn)
            for layer in (record.previewed.sublayers ?? []) where layer is NoteLayer { layer.add(shrink, forKey: "done") }
        } else if record.pin == nil {
            for shape in Self.shapeLayers(in: record.previewed) {
                let undraw = CABasicAnimation(keyPath: "strokeStart")
                undraw.fromValue = 0
                undraw.toValue = 1
                undraw.beginTime = now + hold * 0.8
                undraw.duration = away
                undraw.fillMode = .forwards
                undraw.isRemovedOnCompletion = false
                undraw.timingFunction = CAMediaTimingFunction(name: .easeIn)
                shape.add(undraw, forKey: "done")
            }
            for ink in (record.previewed.sublayers ?? []).compactMap({ $0 as? InkMarkLayer }) {
                ink.undraw(at: now + hold * 0.8, duration: away)
            }
        }
        // A shape un-draws first and fades as the last of it goes.
        let undraws = record.note == nil && record.pin == nil
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 1
        fade.toValue = 0
        fade.beginTime = now + hold + (undraws ? away * 0.5 : 0)
        fade.duration = undraws ? away * 0.5 : away
        fade.fillMode = .forwards
        fade.isRemovedOnCompletion = false
        fade.timingFunction = CAMediaTimingFunction(name: .easeIn)
        record.previewed.add(fade, forKey: "done")
    }

    /// The middle of the top edge of a note's tag, of a pin's teardrop or of a shape's extent, where the check rises to.
    private static func topCentre(of mark: Mark, textStyle: TextStyle, markStyle: MarkStyle) -> CGPoint? {
        if let teardrop = mark.livePin?.teardrop(markStyle.pin).square { return CGPoint(x: teardrop.midX, y: teardrop.minY) }
        if case .text(let text) = mark.geometry {
            let box = TextLayout(text, imageWidth: .greatestFiniteMagnitude, pointScale: 1, style: textStyle.forMark(mark)).box
            return CGPoint(x: box.midX, y: box.minY)
        }
        return mark.shapeExtent.map { CGPoint(x: $0.midX, y: $0.minY) }
    }

    /// A green disc with a white edge and a white check that draws itself on. It springs up from
    /// `start` to `end` as it grows, overshooting a little, and at `leaving` swells and shrinks away.
    private static func check(rising start: CGPoint, to end: CGPoint, size: CGFloat, markStyle: MarkStyle,
                              now: CFTimeInterval, leaving: CFTimeInterval, motion: CGFloat) -> CALayer {
        let badge = CAShapeLayer()
        badge.frame = CGRect(x: end.x - size / 2, y: end.y - size / 2, width: size, height: size)
        badge.path = CGPath(ellipseIn: badge.bounds, transform: nil)
        badge.fillColor = doneColor.cgColor
        badge.strokeColor = markStyle.edgeColor.cgColor
        badge.lineWidth = markStyle.edgeWidth
        badge.shadowOpacity = Float(0.25 * markStyle.shadowOpacity)
        badge.shadowRadius = 2
        badge.shadowOffset = CGSize(width: 0, height: 1)
        let tick = CAShapeLayer()
        tick.frame = badge.bounds
        let path = CGMutablePath()
        path.move(to: CGPoint(x: size * 0.29, y: size * 0.52))
        path.addLine(to: CGPoint(x: size * 0.44, y: size * 0.67))
        path.addLine(to: CGPoint(x: size * 0.72, y: size * 0.36))
        tick.path = path
        tick.fillColor = nil
        tick.strokeColor = CGColor(gray: 1, alpha: 1)
        tick.lineWidth = max(1.75, size * 0.12)
        tick.lineCap = .round
        tick.lineJoin = .round
        badge.addSublayer(tick)
        let rise = CASpringAnimation(keyPath: "position")
        rise.fromValue = NSValue(point: start)
        rise.toValue = NSValue(point: end)
        rise.stiffness = 320
        rise.damping = 15
        rise.beginTime = now
        rise.duration = rise.settlingDuration
        rise.fillMode = .backwards
        badge.add(rise, forKey: "rise")
        let grow = CASpringAnimation(keyPath: "transform.scale")
        grow.fromValue = 0.4
        grow.toValue = 1
        grow.stiffness = 320
        grow.damping = 12
        grow.beginTime = now
        grow.duration = grow.settlingDuration
        grow.fillMode = .backwards
        badge.add(grow, forKey: "grow")
        let away = CAKeyframeAnimation(keyPath: "transform.scale")
        away.values = [1, 1.18, 0]
        away.keyTimes = [0, 0.35, 1]
        away.timingFunctions = [CAMediaTimingFunction(name: .easeOut), CAMediaTimingFunction(name: .easeIn)]
        away.beginTime = leaving
        away.duration = 0.26 * motion
        away.fillMode = .forwards
        away.isRemovedOnCompletion = false
        badge.add(away, forKey: "away")
        let draw = CABasicAnimation(keyPath: "strokeEnd")
        draw.fromValue = 0
        draw.toValue = 1
        draw.beginTime = now + 0.06
        draw.duration = 0.24 * motion
        draw.fillMode = .backwards
        draw.timingFunction = CAMediaTimingFunction(name: .easeOut)
        tick.add(draw, forKey: "draw")
        return badge
    }

    private static func shapeLayers(in layer: CALayer) -> [CAShapeLayer] {
        ([layer as? CAShapeLayer].compactMap { $0 }) + (layer.sublayers ?? []).flatMap(shapeLayers(in:))
    }

    /// The done animation's times at full motion: how long the check shows, and how long the marks
    /// take to leave after it. `finishDuration` is their sum, plus a margin.
    static let doneHold: CFTimeInterval = 0.9
    static let doneAway: CFTimeInterval = 0.45
    static let doneFade: CFTimeInterval = 0.3

    /// When a popover finishing `how` starts to leave, and how long it takes to fade.
    static func popoverLeave(_ how: Finish) -> (after: CFTimeInterval, fade: CFTimeInterval) {
        let motion = Settings.shared.motionScale
        return (how == .done ? doneHold * motion : 0, motion > 0 ? doneAway * motion : doneFade)
    }

    /// How long marks finishing `how` take to leave, before they may be removed.
    static func finishDuration(_ how: Finish) -> TimeInterval {
        let motion = Settings.shared.motionScale
        guard motion > 0 else { return doneFade + 0.05 }
        return ((how == .done ? doneHold : 0) + doneAway) * motion + 0.15
    }
    /// How long an agent's light takes to settle once it has drawn itself on, at full motion.
    static let lightSettle: CFTimeInterval = 0.9
    /// The done state's green, macOS's system green in light mode, and the check's diameter in pt
    /// beside a pin of the default size. A pin of another size scales the check with it.
    static let doneColor = SRGB(hex: "#34C759")!
    private static let checkSize: CGFloat = 16
    private static let checkPinSide = CGFloat(UITweaks().pinSize)
}
