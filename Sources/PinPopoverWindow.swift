import AppKit

/// Keeps a pin's comment in its place (`PinPopoverRule`) and moves it there. The arrow's tip follows the
/// pin in the same step, always. The body follows with it, and slides on a spring where its place jumps.
/// A comment whose pin leaves the picture's frame fades out, and comes back with its pin.
@MainActor
final class PinPopoverWindow {
    let panel: PinPopoverPanel
    let metrics: PinPopoverPlace.Metrics
    private let content: NSView
    /// Whether it moves as it opens, closes and changes places.
    var animates = true
    /// Its pin went out of view, and came back into it, where it may have been shown before.
    var onAway: (() -> Void)?
    var onBack: ((_ wasShown: Bool) -> Void)?
    /// How much of the content's top is cut away: the content keeps its height where the comment is shorter than it.
    var onCut: ((CGFloat) -> Void)?

    private(set) var isOpen = false
    /// Open, with its pin out of view.
    var isAway: Bool { isOpen && place == nil }
    private weak var host: NSView?
    private var around: PinPopoverPlace.Surroundings?
    /// Where it belongs, nil while its pin is out of view, and where it was when the pin went.
    private var place: PinPopoverPlace?
    private var placeBefore: PinPopoverPlace?
    /// The place it is fading out of: before it opens on another side, or as its pin goes.
    private var leaving: PinPopoverPlace?
    private var wanted = PinPopoverPlace.Wanted(height: 0, grown: 0)
    /// How far out of the frame its pin is while it is out of view.
    private var distance: CGFloat = 0
    /// The pin is this near, or nearer, when the hidden panel is made ready for its return.
    private static let nearby: CGFloat = 200

    /// How far the body still is from its place: as its content changes height, and as it slides.
    private struct Offset {
        var along: CGFloat = 0
        var height: CGFloat = 0
    }

    private var growing = Offset(), sliding = Offset()
    /// The content's height as it changes: where the change began, now, and where it ends.
    private var growth: (from: CGFloat, now: CGFloat, to: CGFloat) = (0, 0, 0)
    private lazy var slide = Tween(initial: 0) { [weak self] _ in self?.layOut() }
    /// Out of its marker and back. One that goes and comes back with its pin only fades.
    private lazy var motion = PopoverMotion(name: "PinPopoverWindow.motion") { [weak self] _ in self?.layOut() }
    /// How long it takes to go before it opens on another side, against a close.
    private static let turnPace = 0.3
    /// The arrow's tip on the screen as it closed, where it stays while it goes.
    private var closedTip: CGPoint?
    /// The arrow's tip, the body, its pin's area and what it avoids, on the screen, at the last step.
    private var stepped: Step?
    private struct Step {
        var tip: CGPoint
        var body: CGRect
        var area: CGRect?
        var blocks: [CGRect]
    }

    init(_ content: NSView, metrics: PinPopoverPlace.Metrics) {
        self.content = content
        self.metrics = metrics
        panel = PinPopoverPanel()
    }

    // MARK: Opening and closing

    /// Opens by the pin that `around` describes, in `host`'s coordinates.
    func open(_ around: PinPopoverPlace.Surroundings, over host: NSView) {
        self.host = host
        self.around = around
        isOpen = true
        panel.hold(content)
        place = rule(around).open(wanted)
        if place == nil { panel.takesKeys = false } else { comeIn(.grows) }
    }

    /// Opens it again while it is still closing, from the shape it has and with the speed it has. False once it has gone, or where
    /// it would now be in another place.
    func reopen(_ around: PinPopoverPlace.Surroundings) -> Bool {
        guard !isOpen, motion.isMoving, let from = leaving, let closedTip, let next = rule(around).follow(wanted, from: from),
              next.side == from.side, let tip = onScreen(next)?.tip else { return false }
        let hasMoved = max(abs(tip.x - closedTip.x), abs(tip.y - closedTip.y)) > 1
        guard !hasMoved else { return false }
        self.around = around
        (leaving, self.closedTip, isOpen, place) = (nil, nil, true, next)
        panel.passesPresses = false
        if from != next { slideFrom(from, to: next) }
        comeIn(.grows)
        return true
    }

    /// `gone` runs once it is off the screen, unless it is opened again first.
    func close(gone: @escaping () -> Void = {}) {
        guard isOpen else { return gone() }
        panel.keepLook()
        giveKeysBack()
        leaving = drawnPlace
        closedTip = leaving.flatMap(onScreen)?.tip
        isOpen = false
        place = nil
        panel.takesKeys = false
        panel.stopWatchingPointer()
        panel.passesPresses = true
        slide.stop()
        // Holds itself until it has gone.
        motion.close(animated: animates) {
            self.orderOut()
            gone()
        }
    }

    /// The editor's window takes the keys the comment had.
    func giveKeysBack() {
        guard panel.isKeyWindow, let host, let window = host.window else { return }
        window.makeKey()
        window.makeFirstResponder(host)
    }

    private func comeIn(_ way: PopoverMotion.Way) {
        panel.takesKeys = true
        motion.open(way, animated: animates)
        layOut()
        panel.watchPointer()
        if let window = host?.window, panel.parent == nil { window.addChildWindow(panel, ordered: .above) }
    }

    private func orderOut() {
        panel.stopWatchingPointer()
        panel.parent?.removeChildWindow(panel)
        panel.orderOut(nil)
    }

    private var slideDuration: Double { animates ? Settings.shared.motionUI.relayoutDuration : 0 }

    // MARK: Its place

    private func rule(_ around: PinPopoverPlace.Surroundings) -> PinPopoverRule { PinPopoverRule(metrics, around: around) }

    /// Its pin, or something around it, moved. With `slides` it goes to a new place on a spring: the stack
    /// or the toolbar changed beside it, rather than the picture under it.
    func follow(_ next: PinPopoverPlace.Surroundings, slides: Bool) {
        guard isOpen, let before = around, next != before else { return }
        around = next
        let rule = rule(next)
        if let was = place {
            if let place = rule.follow(wanted, from: was) { take(place, moved: slides ? .itsNeighbour : .itsPin) } else { goAway() }
        } else if let place = placeBefore.map({ rule.follow(wanted, from: $0) }) ?? rule.open(wanted) {
            comeBack(to: place)
        } else {
            getReady(next)
        }
        if let leaving {
            // On its teardrop still, or where it was once the frame has cut that side of the teardrop away.
            let moved = CGPoint(x: leaving.tip.x + next.teardrop.midX - before.teardrop.midX, y: leaving.tip.y + next.teardrop.midY - before.teardrop.midY)
            self.leaving = rule.arrowTip(leaving.side, nearest: moved).map(leaving.with(tip:)) ?? leaving
        }
        layOut()
    }

    /// The content is changing to `wanted`'s height, from the height it has now.
    func want(_ wanted: PinPopoverPlace.Wanted) {
        guard wanted != self.wanted else { return }
        self.wanted = wanted
        guard let around, let place, let next = rule(around).follow(wanted, from: place) else {
            growth = (growth.now, growth.now, wanted.height)
            return
        }
        let drawn = drawnPlace
        growth = (growth.now, growth.now, wanted.height)
        growing = Offset()
        take(next, moved: .itsContent(from: drawn))
        layOut()
    }

    /// The content is `height` tall now, on its way to the height it wants.
    func step(to height: CGFloat) {
        growth.now = height
        layOut()
    }

    /// What moved, and took the comment to another place.
    private enum Mover {
        case itsPin
        case itsNeighbour
        /// Its content changes height, from the place it was drawn at.
        case itsContent(from: PinPopoverPlace?)
    }

    private func take(_ next: PinPopoverPlace, moved mover: Mover) {
        let drawn = drawnPlace
        if let leaving {
            place = next
            // It turned back to the side it was fading out of.
            if leaving.side == next.side {
                self.leaving = nil
                slideFrom(leaving, to: next)
                motion.open(animated: animates)
            }
            return
        }
        if let was = place, was.side != next.side {
            leaving = drawn
            place = next
            motion.close(pace: Self.turnPace, animated: animates) { [weak self] in self?.openOnOtherSide() }
            return
        }
        place = next
        if case .itsContent(let from) = mover {
            guard let from else { return }
            // It moves with its content, in the content's own time, or slides when the content's height stays.
            if growth.from == growth.to { slideFrom(from, to: next) } else {
                growing = Offset(along: from.along - next.along - sliding.along * slide.value, height: from.height - next.height - sliding.height * slide.value)
            }
            return
        }
        var neighbourMoved = false
        if case .itsNeighbour = mover { neighbourMoved = true }
        if let drawn, jumps(to: next, neighbourMoved: neighbourMoved) { slideFrom(drawn, to: next) }
    }

    /// Whether the body moves further in this step than all that could have carried it: its pin with its
    /// area and, unless a neighbour took a new place at once, what it avoids.
    private func jumps(to next: PinPopoverPlace, neighbourMoved: Bool) -> Bool {
        guard let stepped, let now = onScreen(next) else { return false }
        var carried = max(abs(now.tip.x - stepped.tip.x), abs(now.tip.y - stepped.tip.y))
        if let area = stepped.area, let areaNow = now.area { carried = max(carried, Self.farthest(area, areaNow)) }
        if !neighbourMoved, stepped.blocks.count == now.blocks.count {
            carried = zip(stepped.blocks, now.blocks).reduce(carried) { max($0, Self.farthest($1.0, $1.1)) }
        }
        return Self.farthest(stepped.body, now.body) > carried + 1
    }

    private static func farthest(_ a: CGRect, _ b: CGRect) -> CGFloat {
        max(abs(a.minX - b.minX), abs(a.maxX - b.maxX), abs(a.minY - b.minY), abs(a.maxY - b.maxY))
    }

    private func slideFrom(_ drawn: PinPopoverPlace, to next: PinPopoverPlace) {
        let growing = growingNow
        sliding = Offset(along: drawn.along - next.along - growing.along, height: drawn.height - next.height - growing.height)
        slide.set(1)
        slide.animate(to: 0, duration: slideDuration)
    }

    private func openOnOtherSide() {
        guard isOpen, place != nil else { return }
        leaving = nil
        rest()
        motion.open(animated: animates)
    }

    private func rest() {
        slide.stop()
        sliding = Offset()
        growing = Offset()
    }

    // MARK: Its pin out of view

    private func goAway() {
        leaving = drawnPlace
        placeBefore = place
        place = nil
        rest()
        onAway?()
        panel.takesKeys = false
        motion.close(.fades, animated: animates) { [weak self] in
            guard let self, isAway else { return }
            leaving = nil
            orderOut()
        }
    }

    /// Cuts the hidden panel to the outline it will come back with, which takes the glass a few milliseconds,
    /// in a step before the one that shows it.
    private func getReady(_ around: PinPopoverPlace.Surroundings) {
        let pin = around.pin, frame = around.frame
        let dx = min(max(pin.x, frame.minX), frame.maxX) - pin.x, dy = min(max(pin.y, frame.minY), frame.maxY) - pin.y
        let was = distance
        distance = max(abs(dx), abs(dy))
        guard distance < was, distance <= Self.nearby, leaving == nil, let placeBefore else { return }
        var there = around
        there.pin = CGPoint(x: pin.x + dx, y: pin.y + dy)
        there.teardrop = around.teardrop.offsetBy(dx: dx, dy: dy)
        there.area = around.area?.offsetBy(dx: dx, dy: dy)
        if let next = rule(there).follow(wanted, from: placeBefore), let tip = onScreen(next)?.tip {
            draw(next, tip: tip, shares: .faded(0), cutsUnseen: true)
        }
    }

    private func comeBack(to next: PinPopoverPlace) {
        let faded = leaving, wasShown = placeBefore != nil
        leaving = nil
        placeBefore = nil
        place = next
        if let faded, faded.side == next.side { slideFrom(faded, to: next) }
        comeIn(wasShown ? .fades : .grows)
        onBack?(wasShown)
    }

    // MARK: Drawing

    private var standOff: CGFloat { metrics.clear(of: around?.ring ?? 0).standOff }

    private var growingNow: Offset {
        // The content's height comes in whole points, so it may end a part of a point off.
        let whole = growth.to - growth.from, share = abs(growth.to - growth.now) < 1 ? 1 : min(max((growth.now - growth.from) / whole, 0), 1)
        return Offset(along: growing.along * (1 - share), height: growing.height * (1 - share))
    }

    /// The place as drawn now, on its way to `place`.
    private var drawnPlace: PinPopoverPlace? {
        if let leaving { return leaving }
        let growing = growingNow
        return place.map {
            $0.with(along: $0.along + growing.along + sliding.along * slide.value, height: $0.height + growing.height + sliding.height * slide.value)
        }
    }

    private func onScreen(_ place: PinPopoverPlace) -> Step? {
        guard let host, let window = host.window else { return nil }
        func convert(_ rect: CGRect) -> CGRect { window.convertToScreen(host.convert(rect, to: nil)) }
        return Step(tip: convert(CGRect(origin: place.tip, size: .zero)).origin, body: convert(place.body(metrics.clear(of: around?.ring ?? 0))),
                    area: around?.area.map(convert), blocks: (around?.blocks ?? []).map(convert))
    }

    private func layOut() {
        guard let drawn = drawnPlace, let tip = closedTip ?? onScreen(drawn)?.tip else { return }
        if let place { stepped = onScreen(place) }
        draw(drawn, tip: tip, shares: motion.shares)
    }

    private func draw(_ drawn: PinPopoverPlace, tip: CGPoint, shares: PopoverShares, cutsUnseen: Bool = false) {
        let outline = PopoverOutline(side: drawn.side, body: CGSize(width: metrics.width, height: drawn.height.rounded()), along: drawn.along.rounded(),
                                     arrow: metrics.arrow, corner: metrics.corner)
        // As tall as its rows, or as the screen, so a place with less room for it changes neither its size nor the panel's.
        let height = max(outline.body.height, min(growth.now, around?.screen.height ?? growth.now).rounded())
        var cut = height - outline.body.height
        let tip = CGPoint(x: tip.x.rounded(), y: tip.y.rounded())
        func next() -> PopoverPanel.Drawn {
            // Its rows end where the body does, so what does not fit is cut away at the top.
            PopoverPanel.Drawn(outline: outline, shares: shares, thickness: Settings.shared.data.ui.popoverThickness,
                               content: CGRect(x: 0, y: -cut, width: outline.body.width, height: outline.body.height + cut), tip: away(from: tip, on: drawn.side),
                               margin: Settings.shared.data.ui.pinPopoverInset)
        }
        // macOS may show a window that reaches onto another screen on that one alone.
        if cut > 0, let screen = host?.window?.screen, NSScreen.screens.contains(where: { $0 != screen && $0.frame.intersects(next().contentOnScreen) }) { cut = 0 }
        panel.draw(next(), cutsUnseen: cutsUnseen)
        onCut?(cut)
        let seen = min(max(shares.seen, 0), 1)
        if panel.alphaValue != seen { panel.alphaValue = seen }
    }

    /// The arrow's tip, clear of the teardrop and its ring, y up.
    private func away(from teardrop: CGPoint, on side: PinPopoverPlace.Side) -> CGPoint {
        switch side {
        case .right: CGPoint(x: teardrop.x + standOff, y: teardrop.y)
        case .left: CGPoint(x: teardrop.x - standOff, y: teardrop.y)
        case .under: CGPoint(x: teardrop.x, y: teardrop.y - standOff)
        case .over: CGPoint(x: teardrop.x, y: teardrop.y + standOff)
        }
    }
}
