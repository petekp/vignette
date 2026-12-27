import AppKit

/// The sessions an `@`'s words find, listed while the field they are typed in keeps the
/// keyboard (`FieldAtSearch`). An `NSMenu` takes the keyboard for itself, so this list draws the menu's own items (`SessionMenu.item`) as AppKit draws them in the
/// target's menu.
@MainActor
final class SessionList {
    /// What the list hangs from, in screen points.
    struct Place: Equatable {
        var target: NSRect
        /// How far the message field's box, which the target is the top row of, reaches below the target.
        var boxBelow: CGFloat
        /// The part of the screen the Dock and the menu bar leave.
        var visible: NSRect

        static let gap: CGFloat = 4

        private var top: CGFloat { target.minY - boxBelow - Self.gap }
        private var roomBelow: CGFloat { top - visible.minY }
        private var roomAbove: CGFloat { visible.maxY - target.maxY - Self.gap }

        func opensAbove(height: CGFloat) -> Bool { height > roomBelow && roomAbove > roomBelow }

        /// The list's frame: under the target and the box, or over the target, no taller than the room there.
        func frame(for size: NSSize, above: Bool) -> NSRect {
            let height = min(size.height, max(0, above ? roomAbove : roomBelow))
            let x = max(visible.minX, min(target.minX, visible.maxX - size.width)).rounded()
            return NSRect(x: x, y: above ? target.maxY + Self.gap : top - height, width: size.width, height: height)
        }
    }

    /// A row was clicked, by its place among the rows.
    var onClick: ((Int) -> Void)?
    private(set) var isOpen = false
    let panel: NSPanel
    private let rows = SessionListRows()
    private let scroll = NSScrollView()
    private var place: Place?
    private var above = false
    private lazy var fade = Tween(initial: 1) { [weak self] alpha in self?.panel.alphaValue = alpha }
    /// Follows the box as it grows by a line, in the time the box takes.
    private lazy var boxBelow = Tween(initial: 0) { [weak self] _ in self?.fit() }

    init() {
        panel = SessionListPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.animationBehavior = .none
        panel.isMovable = false
        scroll.documentView = rows
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.scrollerStyle = .overlay
        scroll.verticalScrollElasticity = .none
        panel.contentView = Self.surface(holding: scroll)
        rows.onClick = { [weak self] in self?.onClick?($0) }
    }

    /// The menu's glass with the window colour over it (`SessionMenuBacking`), or before macOS 26 its blur.
    private static func surface(holding scroll: NSView) -> NSView {
        let content = NSView()
        content.wantsLayer = true
        content.layer?.cornerRadius = SessionListRows.cornerRadius
        content.layer?.cornerCurve = .continuous
        content.layer?.masksToBounds = true
        func fill(_ view: NSView, in parent: NSView) {
            view.frame = parent.bounds
            view.autoresizingMask = [.width, .height]
            parent.addSubview(view)
        }
        if #available(macOS 26.0, *) {
            fill(SessionMenuBacking(frame: .zero), in: content)
            fill(scroll, in: content)
            let glass = NSGlassEffectView()
            glass.cornerRadius = SessionListRows.cornerRadius
            glass.contentView = content
            return glass
        }
        let blur = NSVisualEffectView()
        blur.material = .menu
        blur.state = .active
        fill(blur, in: content)
        fill(scroll, in: content)
        return content
    }

    /// Lists `groups` with the row at `highlighted` highlighted and the session `target` checked, over
    /// `parent`, whose moves it follows. With no groups it says that no session matches.
    func show(_ groups: [SessionMenu.Group], highlighted: Int?, target: String?, from place: Place, over parent: NSWindow) {
        rows.list(groups, target: target, narrowest: isOpen ? rows.frame.width : 0)
        rows.highlight(highlighted)
        self.place = place
        if !isOpen {
            isOpen = true
            above = place.opensAbove(height: rows.frame.height)
            boxBelow.set(place.boxBelow)
            fade.set(1)
            panel.ignoresMouseEvents = false
        }
        fit()
        rows.showHighlighted()
        if parent.isVisible, panel.parent !== parent {
            panel.parent?.removeChildWindow(panel)
            parent.addChildWindow(panel, ordered: .above)
        }
    }

    /// The list's frame, in global top-left points.
    var globalFrame: CGRect { StateReport.flipped(panel.frame) }

    /// The row at `point`, in global top-left points, by its place among the rows. Nil on a header.
    func row(at point: CGPoint) -> Int? {
        rows.row(at: panel.convertPoint(fromScreen: StateReport.flipped(CGRect(origin: point, size: .zero)).origin))
    }

    func move(to place: Place) {
        guard isOpen, place != self.place else { return }
        let grew = place.boxBelow != self.place?.boxBelow
        self.place = place
        if grew { boxBelow.animate(to: place.boxBelow, duration: 0.25 * Settings.shared.motionScale) }
        fit()
    }

    /// Fades out where it is, as a menu does.
    func close() {
        guard isOpen else { return }
        isOpen = false
        boxBelow.stop()
        rows.rest()
        panel.ignoresMouseEvents = true
        fade.animate(to: 0, duration: 0.15 * Settings.shared.motionScale, fromFirstTick: true) { [weak self] in
            guard let self, !isOpen else { return }
            panel.parent?.removeChildWindow(panel)
            panel.orderOut(nil)
        }
    }

    private func fit() {
        guard isOpen, var place else { return }
        place.boxBelow = boxBelow.value
        let frame = place.frame(for: rows.frame.size, above: above)
        guard frame != panel.frame else { return }
        panel.setFrame(frame, display: true)
        panel.invalidateShadow()
    }
}

/// It never takes the keyboard, so a click on a row leaves it with the message field.
private final class SessionListPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// The rows of `SessionList`, drawn from menu items with AppKit's measurements for a menu on
/// macOS 27.2. The pointer lightens the row it is on and leaves the highlight, which is where Return
/// goes, to the typing and the arrows.
@MainActor
final class SessionListRows: NSView {
    static let cornerRadius: CGFloat = if #available(macOS 26.0, *) { 12 } else { 6 }
    private static let rowHeight: CGFloat = 24
    private static let inset: CGFloat = 5
    private static let headerLeft: CGFloat = 30
    private static let titleLeft: CGFloat = 52
    private static let titleRight: CGFloat = 17
    private static let checkmarkMiddle: CGFloat = 17.5
    private static let logoMiddle: CGFloat = 36.5
    /// As wide as the target's menu is for its search field.
    private static let minWidth: CGFloat = 260

    private struct Line {
        let item: NSMenuItem
        /// The row's place among the rows that pick a session, nil for a header.
        let row: Int?
    }

    /// What `list` last drew, nil once the list has closed.
    private struct Listed: Equatable {
        let groups: [SessionMenu.Group]
        let target: String?
    }

    var onClick: ((Int) -> Void)?
    private var lines: [Line] = []
    private var listed: Listed?
    /// The items the lines draw, whose words `indicators` renders.
    private var items = NSMenu()
    private var indicators: SessionMenuIndicators?
    private var highlighted: Int?
    /// The row the pointer is on, and the one it is pressing.
    private var hovered: Int? { didSet { if hovered != oldValue { needsDisplay = true } } }
    private var pressed: Int? { didSet { if pressed != oldValue { drawHighlight() } } }

    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    func list(_ groups: [SessionMenu.Group], target: String?, narrowest: CGFloat) {
        hovered = nil
        pressed = nil
        // Moving the highlight lists the same rows again.
        let asked = Listed(groups: groups, target: target)
        guard asked != listed else { return }
        listed = asked
        items = NSMenu()
        SessionMenu.add(groups, to: items) { SessionMenu.item(for: $0, selected: $0.id == target) }
        if groups.isEmpty { items.addItem(SessionMenu.noMatchItem()) }
        let indicators = SessionMenuIndicators(menu: items)
        indicators.refresh()
        indicators.onTick = { [weak self] in self?.redrawWorkingRows() }
        self.indicators = indicators

        let sessions = groups.flatMap(\.rows)
        var row = 0
        lines = items.items.map { item in
            guard !item.isSectionHeader, item.isEnabled else { return Line(item: item, row: nil) }
            defer { row += 1 }
            return Line(item: item, row: row)
        }
        let needed = lines.map { line in
            let right = line.item is SessionMenu.IndicatorItem ? 0 : Self.titleRight
            return left(of: line) + ceil(title(of: line, lit: false).size().width) + right
        }
        let words = items.items.compactMap { ($0 as? SessionMenu.IndicatorItem)?.tabStop }.max() ?? 0
        let width = max(needed.max() ?? 0, Self.titleLeft + ceil(words) + Self.titleRight, Self.minWidth, narrowest)
        for case let item as SessionMenu.IndicatorItem in items.items {
            item.tabStop = width - Self.titleLeft - Self.titleRight
            item.render()
        }
        setFrameSize(NSSize(width: width, height: CGFloat(lines.count) * Self.rowHeight + 2 * Self.inset))
        setAccessibilityChildren(sessions.enumerated().map { element(for: $1, at: $0) })
        needsDisplay = true
    }

    func highlight(_ row: Int?) {
        highlighted = row
        drawHighlight()
        guard let line = lines.first(where: { $0.row == row && row != nil }) else { return }
        NSAccessibility.post(element: self, notification: .announcementRequested,
                             userInfo: [.announcement: line.item.title, .priority: NSAccessibilityPriorityLevel.high.rawValue])
    }

    /// Scrolls to the highlighted row, with its header when it is the first under it.
    func showHighlighted() {
        guard let index = lines.firstIndex(where: { $0.row != nil && $0.row == highlighted }) else { return }
        let first = index > 0 && lines[index - 1].row == nil ? index - 1 : index
        let top = index <= 1 ? 0 : frame(ofLine: first).minY
        let bottom = index == lines.count - 1 ? bounds.maxY : frame(ofLine: index).maxY
        scrollToVisible(NSRect(x: 0, y: top, width: bounds.width, height: bottom - top))
    }

    /// The list has closed: nothing in it moves.
    func rest() {
        indicators = nil
        listed = nil
    }

    private func redrawWorkingRows() {
        for (index, line) in lines.enumerated() where (line.item as? SessionMenu.IndicatorItem)?.indicator == .working {
            setNeedsDisplay(frame(ofLine: index))
        }
    }

    private func drawHighlight() {
        for line in lines {
            (line.item as? SessionMenu.IndicatorItem)?.drawHighlighted(isLit(line))
        }
        needsDisplay = true
    }

    private func isLit(_ line: Line) -> Bool { line.row != nil && line.row == pressed ?? highlighted }

    // MARK: Drawing

    private func frame(ofLine index: Int) -> NSRect {
        NSRect(x: 0, y: Self.inset + CGFloat(index) * Self.rowHeight, width: bounds.width, height: Self.rowHeight)
    }

    private func left(of line: Line) -> CGFloat { line.row == nil ? Self.headerLeft : Self.titleLeft }

    /// The item's title, with the colour a menu gives the words that have none of their own.
    private func title(of line: Line, lit: Bool) -> NSAttributedString {
        let title = NSMutableAttributedString(attributedString: line.item.attributedTitle
            ?? NSAttributedString(string: line.item.title, attributes: [.font: NSFont.menuFont(ofSize: 0)]))
        let color: NSColor = lit ? .selectedMenuItemTextColor : line.item.isEnabled ? .labelColor : .disabledControlTextColor
        title.enumerateAttribute(.foregroundColor, in: NSRange(location: 0, length: title.length)) { own, range, _ in
            if own == nil { title.addAttribute(.foregroundColor, value: color, range: range) }
        }
        return title
    }

    override func draw(_ dirtyRect: NSRect) {
        for (index, line) in lines.enumerated() {
            let frame = frame(ofLine: index), lit = isLit(line)
            guard frame.intersects(dirtyRect) else { continue }
            if lit || (line.row != nil && line.row == hovered) {
                (lit ? NSColor.controlAccentColor : .quaternarySystemFill).setFill()
                let radius = Self.cornerRadius - Self.inset
                NSBezierPath(roundedRect: frame.insetBy(dx: Self.inset, dy: 0), xRadius: radius, yRadius: radius).fill()
            }
            let color: NSColor = lit ? .selectedMenuItemTextColor : .labelColor
            if line.item.state == .on, let checkmark = Self.checkmark {
                draw(checkmark, at: NSPoint(x: Self.checkmarkMiddle, y: frame.midY), color: color)
            }
            if line.row != nil, let logo = line.item.image { draw(logo, at: NSPoint(x: Self.logoMiddle, y: frame.midY), color: color) }
            let title = title(of: line, lit: lit)
            title.draw(with: NSRect(x: left(of: line), y: frame.minY + (line.item.isSectionHeader ? 7 : 4),
                                    width: frame.width - left(of: line), height: Self.rowHeight), options: .usesLineFragmentOrigin)
        }
    }

    private static let checkmark = NSImage(systemSymbolName: "checkmark", accessibilityDescription: nil)?
        .withSymbolConfiguration(.init(pointSize: 12, weight: .semibold))

    private func draw(_ image: NSImage, at middle: NSPoint, color: NSColor) {
        let frame = NSRect(x: middle.x - image.size.width / 2, y: middle.y - image.size.height / 2, width: image.size.width, height: image.size.height)
        var drawn = image
        if image.isTemplate {
            drawn = NSImage(size: image.size, flipped: false) { bounds in
                image.draw(in: bounds)
                color.setFill()
                bounds.fill(using: .sourceAtop)
                return true
            }
        }
        drawn.draw(in: frame, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
    }

    // MARK: The pointer

    /// `location` is in the window's coordinates.
    func row(at location: NSPoint) -> Int? {
        let point = convert(location, from: nil)
        guard visibleRect.contains(point) else { return nil }
        return lines.indices.first { frame(ofLine: $0).contains(point) }.flatMap { lines[$0].row }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }

    override func mouseMoved(with event: NSEvent) { hovered = row(at: event.locationInWindow) }
    override func mouseExited(with event: NSEvent) { hovered = nil }
    override func mouseDown(with event: NSEvent) { pressed = row(at: event.locationInWindow) }
    override func mouseDragged(with event: NSEvent) { pressed = row(at: event.locationInWindow) }
    override func mouseUp(with event: NSEvent) {
        let row = pressed
        pressed = nil
        if let row { onClick?(row) }
    }

    // MARK: VoiceOver

    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .list }

    private func element(for row: SessionMenu.Row, at index: Int) -> NSAccessibilityElement {
        let element = SessionListElement()
        element.press = { [weak self] in self?.onClick?(index) }
        element.setAccessibilityRole(.button)
        element.setAccessibilityLabel(row.title)
        element.setAccessibilityHelp(row.tooltip)
        element.setAccessibilityParent(self)
        if let line = lines.firstIndex(where: { $0.row == index }) {
            let frame = frame(ofLine: line)
            element.setAccessibilityFrameInParentSpace(NSRect(x: 0, y: bounds.height - frame.maxY, width: frame.width, height: frame.height))
        }
        return element
    }
}

private final class SessionListElement: NSAccessibilityElement {
    var press: (() -> Void)?
    override func accessibilityPerformPress() -> Bool {
        press?()
        return press != nil
    }
}
