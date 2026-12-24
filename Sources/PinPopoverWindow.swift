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
    /// Its pin went out of view, and came back into it.
    var onAway: (() -> Void)?
    var onBack: (() -> Void)?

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

    /// How far the body still is from its place: as its content changes height, and as it slides.
    private struct Offset {
        var along: CGFloat = 0
        var height: CGFloat = 0
    }

    private var growing = Offset(), sliding = Offset()
    /// The content's height as it changes: where the change began, now, and where it ends.
    private var growth: (from: CGFloat, now: CGFloat, to: CGFloat) = (0, 0, 0)
    private lazy var slide = Tween(initial: 0) { [weak self] _ in self?.layOut() }
    /// 0 for clear and drawn in toward the arrow's tip, 1 for shown whole.
    private lazy var reveal = Tween(initial: 0) { [weak self] _ in self?.layOut() }
    /// The arrow's tip on the screen as it closed, where it stays while it fades out.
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
        if place == nil { panel.takesKeys = false } else { comeIn() }
    }

    func close() {
        guard isOpen else { return }
        giveKeysBack()
        leaving = drawnPlace
        closedTip = leaving.flatMap(onScreen)?.tip
        isOpen = false
        place = nil
        panel.takesKeys = false
        panel.ignoresMouseEvents = true
        slide.stop()
        // Holds itself until it has faded out.
        reveal.animate(to: 0, duration: openDuration) {
            self.orderOut()
            self.reveal.stop()
        }
    }

    /// The editor's window takes the keys the comment had.
    func giveKeysBack() {
        guard panel.isKeyWindow, let host, let window = host.window else { return }
        window.makeKey()
        window.makeFirstResponder(host)
    }

    private func comeIn() {
        panel.takesKeys = true
        layOut()
        if let window = host?.window, panel.parent == nil { window.addChildWindow(panel, ordered: .above) }
        reveal.animate(to: 1, duration: openDuration)
    }

    private func orderOut() {
        panel.parent?.removeChildWindow(panel)
        panel.orderOut(nil)
    }

    private var openDuration: Double { animates ? Settings.shared.motionUI.pinPopoverOpenDuration : 0 }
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
                reveal.animate(to: 1, duration: openDuration)
            }
            return
        }
        if let was = place, was.side != next.side {
            leaving = drawn
            place = next
            reveal.animate(to: 0, duration: openDuration / 2) { [weak self] in self?.openOnOtherSide() }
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
        reveal.animate(to: 1, duration: openDuration)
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
        reveal.animate(to: 0, duration: openDuration) { [weak self] in
            guard let self, isAway else { return }
            leaving = nil
            orderOut()
        }
    }

    private func comeBack(to next: PinPopoverPlace) {
        let faded = leaving
        leaving = nil
        placeBefore = nil
        place = next
        if let faded, faded.side == next.side { slideFrom(faded, to: next) }
        comeIn()
        onBack?()
    }

    // MARK: Drawing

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
        return Step(tip: convert(CGRect(origin: place.tip, size: .zero)).origin, body: convert(place.body(metrics)),
                    area: around?.area.map(convert), blocks: (around?.blocks ?? []).map(convert))
    }

    private func layOut() {
        guard let drawn = drawnPlace, let tip = closedTip ?? onScreen(drawn)?.tip else { return }
        if let place { stepped = onScreen(place) }
        let shown = min(max(reveal.value, 0), 1), from = min(max(Settings.shared.data.ui.pinPopoverOpenFrom, 0), 1), scale = from + (1 - from) * shown
        let along = drawn.along.rounded(), size = CGSize(width: metrics.width, height: drawn.height.rounded())
        let outline = PinPopoverOutline(side: drawn.side, body: CGSize(width: (size.width * scale).rounded(), height: (size.height * scale).rounded()),
                                        along: (along * scale).rounded(), arrow: metrics.arrow, corner: metrics.corner)
        // The body opens out from the arrow's tip, over content that stays still.
        let shift = outline.along - along
        let origin = switch drawn.side {
        case .right: CGPoint(x: 0, y: shift)
        case .left: CGPoint(x: outline.body.width - size.width, y: shift)
        case .under: CGPoint(x: shift, y: 0)
        case .over: CGPoint(x: shift, y: outline.body.height - size.height)
        }
        panel.draw(PinPopoverPanel.Drawn(outline: outline, tip: CGPoint(x: tip.x.rounded(), y: tip.y.rounded()), content: CGRect(origin: origin, size: size)))
        if panel.alphaValue != shown { panel.alphaValue = shown }
    }
}
