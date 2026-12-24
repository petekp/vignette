import AppKit

/// The pin popover's content: its rows, top to bottom, and the Command keys (`CommandKeyView`). Every
/// change moves. Each row sits in a slot whose height moves, and the rows are laid out from those
/// heights at every step, so a row that comes opens its slot, fading in as it is uncovered, a row that
/// goes folds its slot away, fading out, and the rows after them follow, never overlapping. The
/// popover wants the slots' height (`onTarget`, `onHeight`). While it is shorter than that the rows scroll over
/// the foot, the last row, which stays at the bottom, and the newest comment stays in view until the person
/// scrolls. The foot stretches with its slot, so it grows and shrinks with the popover. A row that goes takes no presses and is gone from
/// VoiceOver. Each fade and each slot but the foot's is a spring of its own, so a change that comes
/// during another keeps its velocity. The foot's slot eases out on whole points (`Growth`), so the
/// field growing or losing a line starts at once and stops without a spring's slow settle, and the
/// popover's edge, which AppKit puts on whole points, moves with the field's. A row is the same row
/// from one change to the next while it is the same view.
@MainActor
final class PinPopoverColumn: CommandKeyView {
    /// The slots' height once they have come to rest, as a change begins, and their height at every step.
    var onTarget: ((CGFloat) -> Void)?
    var onHeight: ((CGFloat) -> Void)?
    /// Every row has come to rest, so a row that moved under a still pointer can say whether it is under it.
    var onSettle: (() -> Void)?
    private let width: CGFloat
    private let inset: CGFloat
    private let spacing: CGFloat
    /// The rows top to bottom, those fading out kept where they were.
    private var order: [ObjectIdentifier] = []
    private var places: [ObjectIdentifier: Place] = [:]
    private var link: ScreenLink?
    /// The last step's time. The springs start at the first step, so main-thread work done with the
    /// change that started them delays their motion instead of skipping it.
    private var lastTick: CFTimeInterval?
    private var duration: Double = 0
    private var growth = Growth(duration: 0, power: 1)
    private var givenHeight: CGFloat?
    private let scroll = NSScrollView()
    private let rowsView = ColumnRowsView()
    private let topFade = CAGradientLayer()
    private var foot: ObjectIdentifier?
    /// The height of all the rows over the foot.
    private var rowsHeight: CGFloat = 0
    /// How far down the rows the person has scrolled: the place in them that is at the top of what shows. Nil while they
    /// show the newest, and stay there as they change.
    private var readFrom: CGFloat?
    /// The comment the keyboard is on. Its keys delete it and edit it, so it stays in view as the column is cut and its rows change.
    weak var focused: CommentRow?
    private var isPlacing = false
    /// How much of the column's top the popover cuts away, being shorter than it. The rows scroll in what is left.
    private(set) var cutTop: CGFloat = 0
    private var insetTimer: Timer?
    private var pointerArea: NSTrackingArea?
    private var scrolled: NSObjectProtocol?
    /// How far from the top the rows fade out under it while they are scrolled.
    static let fadeHeight: CGFloat = 22

    /// How the foot's slot eases out: over `duration`, covering `1 - (1 - t)^power` of the way at
    /// `t` of the duration. A power of 1 is linear, and each one above it starts faster and slows more
    /// toward the end.
    struct Growth {
        var duration: Double
        var power: Double

        func share(at progress: Double) -> Double { 1 - pow(1 - progress, max(1, power)) }
    }

    /// A row in its slot, which clips it while the row is taller than the slot. The slot holds the
    /// row's height and the spacing under it.
    private struct Place {
        let view: NSView
        let slot: NSView
        let top: NSLayoutConstraint
        let slotHeight: NSLayoutConstraint
        var rowHeight: CGFloat
        var extent: Motion
        var alpha: Motion
        var leaving: Bool

        var settled: Bool { extent.settled && alpha.settled }
    }

    /// A value moving to its target: on a critically damped spring, stepped in closed form
    /// (`Tween.spring`), or easing out on whole points (`Growth`), from where it is when its target
    /// changes to the nearest whole point, never passing it.
    private struct Motion {
        enum Curve { case spring, easeOut }

        let curve: Curve
        private(set) var value: CGFloat
        private var velocity: CGFloat = 0
        private var start: CGFloat
        private var progress: Double = 1
        var target: CGFloat {
            didSet {
                guard curve == .easeOut else { return }
                target = target.rounded()
                guard target != oldValue else { return }
                start = value
                progress = 0
            }
        }

        init(_ value: CGFloat, _ curve: Curve = .spring) {
            let value = curve == .easeOut ? value.rounded() : value
            self.curve = curve
            self.value = value
            start = value
            target = value
        }

        var settled: Bool { value == target && velocity == 0 }

        mutating func step(_ dt: Double, settling duration: Double, growth: Growth) {
            guard !settled else { return }
            switch curve {
            case .spring:
                (value, velocity) = Tween.spring(value: value, velocity: velocity, target: target, settling: duration, dt: dt)
                if Tween.settled(value: value, velocity: velocity, target: target) {
                    value = target
                    velocity = 0
                }
            case .easeOut:
                progress = growth.duration > 0 ? min(1, progress + dt / growth.duration) : 1
                value = progress < 1 ? (start + (target - start) * growth.share(at: progress)).rounded() : target
            }
        }
    }

    /// Rows `width` wide less `inset` on each side, `spacing` apart, `inset` from the top and the bottom.
    init(width: CGFloat, inset: CGFloat, spacing: CGFloat) {
        self.width = width
        self.inset = inset
        self.spacing = spacing
        super.init(frame: CGRect(x: 0, y: 0, width: width, height: 2 * inset))
        scroll.drawsBackground = false
        scroll.scrollerStyle = .overlay
        scroll.autohidesScrollers = true
        scroll.verticalScrollElasticity = .none
        scroll.horizontalScrollElasticity = .none
        scroll.automaticallyAdjustsContentInsets = false
        scroll.documentView = rowsView
        scroll.wantsLayer = true
        scroll.setAccessibilityLabel("Comments")
        addSubview(scroll)
        topFade.colors = [NSColor.clear.cgColor, NSColor.black.cgColor]
        topFade.actions = ["bounds": NSNull(), "position": NSNull(), "startPoint": NSNull(), "endPoint": NSNull()]
        rowsView.isLeaving = { [weak self] view in self?.places.values.contains { $0.leaving && ($0.view === view || view.isDescendant(of: $0.view)) } ?? false }
        scrolled = NotificationCenter.default.addObserver(forName: NSView.boundsDidChangeNotification, object: scroll.contentView, queue: nil) { [weak self] _ in
            MainActor.assumeIsolated { self?.rowsScrolled() }
        }
    }

    isolated deinit {
        insetTimer?.invalidate()
        if let scrolled { NotificationCenter.default.removeObserver(scrolled) }
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    /// Shows `rows`, top to bottom, then `foot`, the rows moving to them over `duration` and the foot's
    /// height on `growth`, each at once when it takes no time or the column is not on screen yet.
    func show(_ rows: [NSView], foot: NSView, over duration: Double, growth: Growth) {
        let onScreen = window != nil && !NSScreen.screens.isEmpty
        let rowsMove = onScreen && duration > 0
        let footGrows = onScreen && growth.duration > 0
        self.duration = duration
        self.growth = growth
        self.foot = ObjectIdentifier(foot)
        let rows = rows + [foot]
        let ids = rows.map(ObjectIdentifier.init)
        let kept = Set(ids)
        var merged = ids
        for (index, id) in order.enumerated() where !kept.contains(id) {
            guard rowsMove, var place = places[id] else {
                places[id]?.slot.removeFromSuperview()
                places[id] = nil
                continue
            }
            place.leaving = true
            place.extent.target = 0
            place.alpha.target = 0
            places[id] = place
            let before = order[..<index].last { merged.contains($0) }
            merged.insert(id, at: before.flatMap { merged.firstIndex(of: $0) }.map { $0 + 1 } ?? 0)
        }
        order = merged
        for row in rows {
            let id = ObjectIdentifier(row)
            let rowHeight = row.fittingSize.height
            var place = places[id] ?? add(row, opening: rowsMove, stretching: row === foot)
            place.leaving = false
            place.rowHeight = rowHeight
            place.extent.target = rowHeight + spacing
            place.alpha.target = 1
            let heightAtOnce = row === foot ? !footGrows : !rowsMove
            if heightAtOnce { place.extent = Motion(rowHeight + spacing, place.extent.curve) }
            if !rowsMove { place.alpha = Motion(1) }
            places[id] = place
        }
        onTarget?(places.values.reduce(2 * inset - spacing) { $0 + $1.extent.target })
        apply()
        if rowsMove || footGrows, !places.values.allSatisfy(\.settled) {
            if link == nil {
                lastTick = nil
                link = ScreenLink(self, #selector(tick))
            }
        } else {
            stopTicking()
        }
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let hit = super.hitTest(point)
        var view = hit
        while let ancestor = view, ancestor !== self {
            if places[ObjectIdentifier(ancestor)]?.leaving == true { return self }
            view = ancestor.superview
        }
        return hit
    }

    /// Scrolls to the newest comment, and keeps it in view as the rows change.
    func showNewest() {
        readFrom = nil
        placeRows()
    }

    /// The popover is shorter than the column by `top`, which keeps its own height.
    func cut(top: CGFloat) {
        if cutTop != top {
            cutTop = top
            placeRows()
            insetTimer?.invalidate()
            insetTimer = nil
        }
        guard scroll.contentInsets.top != cutTop, insetTimer == nil else { return }
        insetTimer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.insetTimer = nil
                if let window = self.window, window.isVisible, self.bounds.contains(self.convert(window.mouseLocationOutsideOfEventStream, from: nil)) { self.letScrollToFirst() }
            }
        }
    }

    /// Lets the rows scroll until the first comment is clear of what is cut away. A new inset makes AppKit draw all
    /// the labels again, so it waits for the keyboard, VoiceOver, or the pointer over a cut that holds still.
    func letScrollToFirst() {
        guard scroll.contentInsets.top != cutTop else { return }
        // AppKit scrolls the rows by the change, which is not the person's own scroll.
        isPlacing = true
        scroll.contentInsets.top = cutTop
        isPlacing = false
        placeRows()
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let pointerArea { removeTrackingArea(pointerArea) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)
        addTrackingArea(area)
        pointerArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        if insetTimer == nil { letScrollToFirst() }
    }

    /// Whether `point`, in the window, is on the part of the column that shows.
    func shows(_ point: CGPoint) -> Bool { bounds.height - convert(point, from: nil).y >= cutTop }

    private func rowsScrolled() {
        guard !isPlacing else { return }
        let shown = scroll.contentView.bounds
        readFrom = shown.maxY >= rowsHeight - 1 ? nil : shown.minY + cutTop
        fadeTop()
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        placeRows()
    }

    /// A slot for `view`, shut and clear when it opens on screen. A stretching view is as tall as its slot.
    private func add(_ view: NSView, opening: Bool, stretching: Bool) -> Place {
        let slot = NSView()
        slot.wantsLayer = true
        slot.translatesAutoresizingMaskIntoConstraints = false
        view.translatesAutoresizingMaskIntoConstraints = false
        slot.addSubview(view)
        let holder = stretching ? self : rowsView
        holder.addSubview(slot)
        let top = slot.topAnchor.constraint(equalTo: holder.topAnchor, constant: inset)
        let slotHeight = slot.heightAnchor.constraint(equalToConstant: 0)
        [top, slotHeight, slot.leadingAnchor.constraint(equalTo: holder.leadingAnchor, constant: inset),
         slot.widthAnchor.constraint(equalToConstant: width - 2 * inset),
         view.topAnchor.constraint(equalTo: slot.topAnchor), view.leadingAnchor.constraint(equalTo: slot.leadingAnchor),
         view.widthAnchor.constraint(equalTo: slot.widthAnchor)].forEach { $0.isActive = true }
        if stretching { view.bottomAnchor.constraint(equalTo: slot.bottomAnchor, constant: -spacing).isActive = true }
        return Place(view: view, slot: slot, top: top, slotHeight: slotHeight, rowHeight: 0,
                     extent: Motion(0, stretching ? .easeOut : .spring), alpha: Motion(opening ? 0 : 1), leaving: false)
    }

    @objc private func tick(_ link: CADisplayLink) {
        let now = CACurrentMediaTime()
        let dt = lastTick.map { now - $0 } ?? 0
        lastTick = now
        for id in order {
            places[id]?.extent.step(dt, settling: duration, growth: growth)
            places[id]?.alpha.step(dt, settling: duration, growth: growth)
        }
        apply()
        if places.values.allSatisfy(\.settled) { stopTicking() }
    }

    /// Lays the slots out from their heights, drops the rows that have folded away, and tells the popover
    /// their height.
    private func apply() {
        order.removeAll { id in
            guard let place = places[id], place.leaving, place.settled else { return false }
            place.slot.removeFromSuperview()
            places[id] = nil
            return true
        }
        var y = inset
        for id in order {
            guard let place = places[id] else { continue }
            if id != foot, place.top.constant != y { place.top.constant = y }
            if place.slotHeight.constant != place.extent.value { place.slotHeight.constant = place.extent.value }
            if place.view.alphaValue != place.alpha.value { place.view.alphaValue = place.alpha.value }
            let clips = place.extent.value < place.rowHeight
            if place.slot.layer?.masksToBounds != clips { place.slot.layer?.masksToBounds = clips }
            if id == foot { rowsHeight = y }
            y += place.extent.value
        }
        let height = order.isEmpty ? 2 * inset : max(2 * inset, y - spacing + inset)
        if givenHeight != height {
            givenHeight = height
            onHeight?(height)
        }
        placeRows()
    }

    /// Puts the foot at the bottom and the rows over it, scrolling in the room that leaves them.
    private func placeRows() {
        guard let foot, let place = places[foot] else { return }
        let footTop = max(0, bounds.height - inset + spacing - place.extent.value)
        if place.top.constant != footTop { place.top.constant = footTop }
        isPlacing = true
        defer { isPlacing = false }
        let room = CGRect(x: 0, y: bounds.height - footTop, width: width, height: footTop), rows = CGRect(x: 0, y: 0, width: width, height: rowsHeight)
        if scroll.frame != room { scroll.frame = room }
        if rowsView.frame != rows { rowsView.frame = rows }
        // Heights are drawn in whole points, so a point less room than the rows is not scrolling.
        let scrolls = rowsHeight > footTop - cutTop + 1
        if scroll.hasVerticalScroller != scrolls {
            scroll.hasVerticalScroller = scrolls
            scroll.verticalScrollElasticity = scrolls ? .automatic : .none
        }
        let top = -cutTop, end = max(top, rowsHeight - footTop)
        var next = end
        if scrolls, let readFrom { next = min(max(readFrom - cutTop, top), end) }
        if scrolls, let focused { next = bringing(focused, into: footTop, from: next) }
        if scroll.contentView.bounds.minY != next {
            scroll.contentView.scroll(to: CGPoint(x: 0, y: next))
            scroll.reflectScrolledClipView(scroll.contentView)
        }
        fadeTop()
    }

    /// The scroll nearest to `next` that shows `row` clear of the fade, or its top where it is taller than the room for it.
    private func bringing(_ row: CommentRow, into footTop: CGFloat, from next: CGFloat) -> CGFloat {
        guard let place = places[ObjectIdentifier(row)], !place.leaving else { return next }
        let rowTop = place.top.constant
        return min(max(next, rowTop + place.rowHeight - footTop), max(0, rowTop - Self.fadeHeight) - cutTop)
    }

    /// The rows fade out at the top while some are scrolled out there.
    private func fadeTop() {
        let height = scroll.bounds.height, fade = min(Self.fadeHeight, scroll.contentView.bounds.minY + cutTop)
        guard fade > 1, height > cutTop + fade else {
            scroll.layer?.mask = nil
            return
        }
        topFade.frame = scroll.bounds
        let topIsZero = scroll.isFlipped
        func across(_ y: CGFloat) -> CGPoint { CGPoint(x: 0.5, y: topIsZero ? y / height : 1 - y / height) }
        topFade.startPoint = across(cutTop)
        topFade.endPoint = across(cutTop + fade)
        if scroll.layer?.mask !== topFade { scroll.layer?.mask = topFade }
    }

    private func stopTicking() {
        guard let link else { return }
        link.invalidate()
        self.link = nil
        onSettle?()
    }
}

/// The rows that scroll. One that is going is gone from VoiceOver.
private final class ColumnRowsView: NSView {
    var isLeaving: ((NSView) -> Bool)?
    override var isFlipped: Bool { true }

    override func accessibilityChildren() -> [Any]? {
        super.accessibilityChildren()?.filter { child in
            guard let view = child as? NSView else { return true }
            return isLeaving?(view) != true
        }
    }
}
