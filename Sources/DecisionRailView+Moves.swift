import AppKit
import SwiftUI

extension DecisionRailView {
    /// The rail's motion with the question scrolled as far as it is now, which the person changes without a move.
    var scrolledMotion: DecisionRailMotion? {
        var motion = motion
        motion?.scrolled(to: question.contentView.bounds.minY)
        return motion
    }

    /// Takes the rail to the heights its parts ask for: at once the first time, and on a spring from then on. `press` is the
    /// time of the press that asked for it.
    func move(from press: CFTimeInterval? = nil) {
        moveIsWaiting = false
        let isFolded = list.rail.isFolded
        guard cards.allSatisfy({ $0.isMeasured || isFolded && !$0.size.isAnswer }) else { return }
        let sizes = cards.map(\.size)
        parts.options = DecisionRailPlaces.optionsHeight(sizes, isFolded: isFolded)
        guard parts.isMeasured else { return }
        let fit = DecisionRailFit(parts, fixed: Self.footTop + Self.wordsTop + Self.sendRowHeight + Self.footBottom, oneLine: Self.oneLine, room: model.room)
        let scrolled = question.contentView.bounds.minY
        let furthest = max(0, fit.head + fit.options + fit.foot - fit.shownQuestion)
        let next = DecisionRailPose(fit, isFolded: isFolded, scroll: min(scrolled, furthest))
        let now = CACurrentMediaTime()
        if var motion = scrolledMotion {
            motion.move(to: next, duration: Settings.shared.motionUI.relayoutDuration, at: now)
            self.motion = motion
        } else {
            motion = DecisionRailMotion(at: next)
        }
        wordsState.show(.init(placeholder: wordsState.value.placeholder, height: fit.words))
        question.hasVerticalScroller = fit.questionScrolls
        question.verticalScrollElasticity = fit.questionScrolls ? .automatic : .none
        placesParts = true
        place(pictureTop: model.place.pictureTop, at: now)
        question.contentView.scroll(to: NSPoint(x: 0, y: next.scroll))
        placesParts = false
        if model.naturalHeight != fit.natural { model.naturalHeight = fit.natural }
        lookAgain()
        guard let motion, motion.isMoving(at: now) else { return }
        frames.move(from: press)
        showCardsAtRest()
    }

    /// Shows the words that waited for the end of the fold.
    private func showCardsAtRest() {
        guard let motion else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + motion.end - CACurrentMediaTime()) { [weak self] in
            guard let self, self.motion?.isMoving(at: CACurrentMediaTime()) == false else { return }
            frames.rest()
            cards.forEach(show)
        }
    }

    func places(_ pose: DecisionRailPose, pictureTop: CGFloat? = nil) -> DecisionRailPlaces {
        DecisionRailPlaces(pose, rows: cards.map(\.size), pictureTop: pictureTop ?? model.place.pictureTop, room: model.room)
    }

    /// Puts every part where it comes to rest, and has the window server play the way there from `now`.
    func place(pictureTop: CGFloat, at now: CFTimeInterval = CACurrentMediaTime()) {
        guard let motion else { return }
        let rest = places(motion.target, pictureTop: pictureTop)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let step = 1.0 / 120, end = motion.end
        let way = motion.isMoving(at: now) ? stride(from: now, to: end, by: step).map { places(motion.pose(at: $0), pictureTop: pictureTop) } : []
        let tallest = (way + [rest]).map(\.pose.height).max() ?? rest.pose.height
        fit(rest, glassHeight: tallest.rounded(.up))
        for piece in pieces() { piece.play(way, to: rest, from: now, step: step) }
    }

    private func fit(_ places: DecisionRailPlaces, glassHeight: CGFloat) {
        let pose = places.pose, width = Self.width, side = Self.side, card = Self.cardWidth
        let frame = NSRect(x: Self.padding, y: Self.padding + places.top, width: width, height: pose.height)
        shown.frame = bounds
        shade.frame = frame
        shade.fit(height: pose.height)
        body.frame = frame
        glass.frame = NSRect(x: 0, y: 0, width: width, height: glassHeight)
        edge.frame = frame.insetBy(dx: -0.5, dy: -0.5)
        question.frame = NSRect(x: 0, y: 0, width: width, height: pose.shownQuestion)
        document.frame = NSRect(x: 0, y: 0, width: width, height: pose.head + pose.options + pose.foot)
        head.frame = NSRect(x: side, y: 0, width: card, height: pose.head)
        options.frame = NSRect(x: side, y: pose.head + DecisionRailPlaces.listTop, width: card, height: pose.options - DecisionRailPlaces.listTop)
        foot.frame = NSRect(x: side, y: pose.head + pose.options, width: card, height: pose.foot)
        for (view, row) in zip(cards, places.rows) {
            view.frame = NSRect(x: 0, y: row.top, width: card, height: row.height)
            let inner = NSRect(x: 0, y: Self.optionGap / 2, width: card, height: max(0, row.height - Self.optionGap))
            view.face.frame = inner
            view.words.frame = NSRect(x: 0, y: inner.minY, width: card, height: max(0, view.size.full - Self.optionGap))
            view.shown = row.opacity
            view.words.layer?.opacity = Float(row.words)
            view.detail.opacity = Float(row.detail)
        }
        box.frame = NSRect(x: side, y: pose.shownQuestion + Self.footTop, width: card, height: Self.wordsTop + pose.words + Self.sendRowHeight)
        boxFace.frame = box.bounds
        words.frame = NSRect(x: 0, y: Self.wordsTop, width: card, height: pose.words)
        send.frame = NSRect(x: 0, y: Self.wordsTop + pose.words, width: card, height: Self.sendRowHeight)
        under.frame = NSRect(x: side, y: box.frame.maxY, width: card, height: pose.under)
    }

    private func pieces() -> [RailMove<DecisionRailPlaces>] {
        var pieces: [RailMove<DecisionRailPlaces>] = [RailMove(shade.layer, .y) { $0.top }, RailMove(body.layer, .y) { $0.top }, RailMove(edge.layer, .y) { $0.top },
                      RailMove(shade.lower, .height) { $0.pose.height }, RailMove(shade.lowerShape, .y) { $0.pose.height },
                      RailMove(body.layer, .height) { $0.pose.height }, RailMove(edge.layer, .height) { $0.pose.height },
                      RailMove(question.layer, .height) { $0.pose.shownQuestion }, RailMove(question.contentView.layer, .height) { $0.pose.shownQuestion },
                      RailMove(document.layer, .y) { -$0.pose.scroll },
                      RailMove(head.layer, .height) { $0.pose.head },
                      RailMove(options.layer, .y) { $0.pose.head }, RailMove(options.layer, .height) { $0.pose.options },
                      RailMove(foot.layer, .y) { $0.pose.head + $0.pose.options }, RailMove(foot.layer, .height) { $0.pose.foot },
                      RailMove(box.layer, .y) { $0.pose.shownQuestion }, RailMove(box.layer, .height) { $0.pose.words },
                      RailMove(boxFace.layer, .height) { $0.pose.words }, RailMove(words.layer, .height) { $0.pose.words },
                      RailMove(send.layer, .y) { $0.pose.words },
                      RailMove(under.layer, .y) { $0.pose.shownQuestion + $0.pose.words }, RailMove(under.layer, .height) { $0.pose.under }]
        for (index, card) in cards.enumerated() {
            pieces += [RailMove(card.layer, .y) { $0.rows[index].top }, RailMove(card.layer, .height) { $0.rows[index].height },
                       RailMove(card.face.layer, .height) { $0.rows[index].height }, RailMove(card.layer, .opacity) { $0.rows[index].opacity },
                       RailMove(card.words.layer, .opacity) { $0.rows[index].words }, RailMove(card.detail, .opacity) { $0.rows[index].detail }]
        }
        return pieces
    }

    // MARK: Fades and the pulse

    /// In: slides a little from the picture and settles on a spring. Out: a short fade back.
    func enter(animated: Bool) {
        let isShown = model.shown, scale = Settings.shared.motionScale
        let duration = !animated ? 0 : (isShown ? 0.4 : 0.18) * scale, bounce = isShown ? 0.15 : 0
        guard let layer = shown.layer else { return }
        RailFade.play(layer, "opacity", from: CGFloat(layer.opacity), to: isShown ? 1 : 0, duration: duration, bounce: bounce) { layer.opacity = Float($0) }
        RailFade.play(layer, "sublayerTransform.translation.x", from: layer.sublayerTransform.m41, to: isShown ? 0 : -10, duration: duration, bounce: bounce) {
            layer.sublayerTransform = CATransform3DMakeTranslation($0, 0, 0)
        }
    }

    /// With Reduce Motion the list and the foot fade to faint before they change, and back in after.
    func dim(_ isSwapping: Bool) {
        let duration = (isSwapping ? DecisionRailModel.swapFade : 0.15) * Settings.shared.fadeScale
        for layer in [options.layer, foot.layer].compactMap(\.self) {
            RailFade.play(layer, "opacity", from: CGFloat(layer.opacity), to: isSwapping ? SendTitleMotion.swap : 1, duration: duration) { layer.opacity = Float($0) }
        }
    }

    func pulse() {
        let motion = Settings.shared.motionScale
        guard motion > 0, let layer = options.layer else { return }
        let timeline = KeyframeTimeline(initialValue: CGFloat(1)) {
            SpringKeyframe(1.025, duration: 0.12 * motion)
            SpringKeyframe(1, duration: 0.3 * motion, spring: .bouncy)
        }
        let middle = layer.bounds.midY, animation = CAKeyframeAnimation(keyPath: "sublayerTransform")
        animation.values = stride(from: 0, through: timeline.duration, by: 1.0 / 120).map { time in
            let scale = timeline.value(time: time)
            return CATransform3DTranslate(CATransform3DScale(CATransform3DMakeTranslation(0, middle, 0), scale, scale, 1), 0, -middle, 0)
        }
        animation.duration = timeline.duration
        layer.add(animation, forKey: "pulse")
    }
}

/// One property of one layer during a move of the rail, or of Send's title.
struct RailMove<Step> {
    enum Property: String {
        case x = "position.x"
        case y = "position.y"
        case width = "bounds.size.width"
        case height = "bounds.size.height"
        case opacity
    }

    let layer: CALayer?
    let property: Property
    let value: (Step) -> CGFloat

    init(_ layer: CALayer?, _ property: Property, _ value: @escaping (Step) -> CGFloat) {
        self.layer = layer
        self.property = property
        self.value = value
    }

    /// Plays `way`, a step each `step` seconds from `start`, as what is added to the property at rest.
    func play(_ way: [Step], to rest: Step, from start: CFTimeInterval, step: Double, mode: CAAnimationCalculationMode = .cubic) {
        guard let layer else { return }
        let key = "rail \(property.rawValue)", last = value(rest)
        var offsets = way.map { value($0) - last }
        guard offsets.contains(where: { abs($0) > 0.001 }) else { return layer.removeAnimation(forKey: key) }
        offsets.append(0)
        let animation = CAKeyframeAnimation(keyPath: property.rawValue)
        animation.values = offsets
        animation.calculationMode = mode
        animation.isAdditive = true
        animation.beginTime = layer.convertTime(start, from: nil)
        animation.duration = Double(way.count) * step
        animation.fillMode = .backwards
        layer.add(animation, forKey: key)
    }
}

/// A spring to a new value, added to the ones still on their way, so one that turns around keeps its speed.
@MainActor
enum RailFade {
    static func play(_ layer: CALayer, _ keyPath: String, from: CGFloat, to target: CGFloat, duration: Double, bounce: Double = 0, delay: Double = 0,
                     set: (CGFloat) -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        set(target)
        guard duration > 0, from != target else { return }
        let spring = CASpringAnimation(perceptualDuration: duration, bounce: bounce)
        spring.keyPath = keyPath
        spring.isAdditive = true
        spring.fromValue = from - target
        spring.toValue = 0
        spring.duration = spring.settlingDuration
        if delay > 0 {
            spring.beginTime = layer.convertTime(CACurrentMediaTime(), from: nil) + delay
            spring.fillMode = .backwards
        }
        layer.add(spring, forKey: nil)
    }
}
