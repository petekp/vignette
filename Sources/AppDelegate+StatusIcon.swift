import AppKit

extension AppDelegate {
    /// The status item's button when a person can see it: not turned off, and not hidden by macOS
    /// for want of room (`MenuBarIntro.canSee`).
    var visibleStatusButton: NSStatusBarButton? {
        statusItem?.button.flatMap { MenuBarIntro.canSee($0) ? $0 : nil }
    }

    func updateStatusItem() {
        if settings.data.hideMenuBarIcon {
            if let item = statusItem { NSStatusBar.system.removeStatusItem(item) }
            statusItem = nil
            return
        }
        guard statusItem == nil else { return }
        // On a crowded menu bar macOS drops a new item into the space under the notch, where it is
        // invisible. Seed a spot near the right edge once; after that macOS remembers where the user drags it.
        let positionKey = "NSStatusItem Preferred Position \(Identity.statusItemAutosaveName)"
        if UserDefaults.standard.object(forKey: positionKey) == nil { UserDefaults.standard.set(80, forKey: positionKey) }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.autosaveName = NSStatusItem.AutosaveName(Identity.statusItemAutosaveName)
        let image = NSImage(named: "MenuBarIcon")
        image?.isTemplate = true
        image?.accessibilityDescription = Identity.name
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        statusItem = item
        statusCount.show(0, on: item)
        statusCount.icon = image
        menuBarIntro.iconArea = { [statusCount] in statusCount.iconArea(in: $0) }
    }

    /// The hole is half a point smaller than the dot it frames, so the two overlap and no background
    /// shows between them.
    static func ring(size: CGFloat, hole: CGFloat) -> NSImage {
        let image = NSImage(size: NSSize(width: size, height: size), flipped: false) { rect in
            NSBezierPath(ovalIn: rect).fill()
            NSGraphicsContext.current?.compositingOperation = .destinationOut
            let inner = (size - hole) / 2 + 0.25
            NSBezierPath(ovalIn: rect.insetBy(dx: inner, dy: inner)).fill()
            return true
        }
        image.isTemplate = true
        return image
    }

    /// The icon with a clear circle filling `dot`, which is in the coordinates of `area`. The icon is drawn there at its own
    /// size, centred.
    static func icon(_ icon: NSImage, clearedAround dot: NSRect, in area: NSRect, flipped: Bool) -> NSImage {
        let size = icon.size
        let origin = NSPoint(x: (area.width - size.width) / 2, y: (area.height - size.height) / 2)
        var center = NSPoint(x: dot.midX - origin.x, y: dot.midY - origin.y)
        if flipped { center.y = size.height - center.y }
        let radius = dot.width / 2
        let image = NSImage(size: size, flipped: false) { rect in
            icon.draw(in: rect)
            NSGraphicsContext.current?.compositingOperation = .destinationOut
            NSBezierPath(ovalIn: NSRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)).fill()
            return true
        }
        image.isTemplate = true
        return image
    }

    /// A dot at the icon's top right while the screenshots folder can't be read, in yellow, or while
    /// an update waits, in the accent colour, so it reads as news rather than as part of the icon. The
    /// folder wins when both hold, since Vignette shows nothing until it reads; the menu lists both.
    /// An outline in the icon's own colour keeps it visible on any menu bar, and a clear gap cut into
    /// the icon keeps it off the glyph's stroke. They appear and leave together.
    func showStatusDot() {
        let wanted = folderUnreadable || updater?.waiting != nil
        let color = folderUnreadable ? NSColor.systemYellow : NSColor.controlAccentColor
        guard let button = statusItem?.button, let icon = NSImage(named: "MenuBarIcon") else {
            statusDot.badge = nil
            statusDot.exit = nil
            return
        }
        defer { if wanted { statusDot.fill?.layer?.backgroundColor = color.cgColor } }
        let duration = 0.3 * settings.motionScale
        let dotSize: CGFloat = 4, outline: CGFloat = 1, gap: CGFloat = 1
        let size = dotSize + outline * 2
        let bounds = statusCount.iconArea(in: button)
        let frame = NSRect(x: bounds.maxX - 1 - size, y: button.isFlipped ? 0 : bounds.height - size, width: size, height: size)
        if wanted, statusDot.badge == nil, let leaving = statusDot.exit?.badge {
            statusDot.exit = nil
            statusDot.badge = leaving
            setIcon(Self.icon(icon, clearedAround: frame.insetBy(dx: -gap, dy: -gap), in: bounds, flipped: button.isFlipped), on: button, fading: duration)
            springDot(leaving, appearing: true, duration: duration)
        } else if wanted, statusDot.badge == nil {
            let badge = NSView(frame: frame)
            badge.autoresizingMask = [.maxXMargin, button.isFlipped ? .maxYMargin : .minYMargin]
            badge.wantsLayer = true
            // A template image, so the menu bar draws the outline in the icon's colour: white on a
            // dark bar, black on a light one.
            let ring = NSImageView(frame: badge.bounds)
            ring.imageScaling = .scaleNone
            ring.image = Self.ring(size: size, hole: dotSize)
            badge.addSubview(ring)
            let dot = NSView(frame: badge.bounds.insetBy(dx: outline, dy: outline))
            dot.wantsLayer = true
            dot.layer?.cornerRadius = dotSize / 2
            badge.addSubview(dot)
            statusDot.fill = dot
            setIcon(Self.icon(icon, clearedAround: frame.insetBy(dx: -gap, dy: -gap), in: bounds, flipped: button.isFlipped), on: button, fading: duration)
            button.addSubview(badge)
            statusDot.badge = badge
            guard duration > 0 else { return }
            badge.hideOnStatusItem(small: true)
            springDot(badge, appearing: true, duration: duration)
        } else if !wanted, let badge = statusDot.badge {
            statusDot.badge = nil
            let exit = DotExit(badge)
            statusDot.exit = exit
            icon.isTemplate = true
            setIcon(icon, on: button, fading: duration)
            springDot(badge, appearing: false, duration: duration, exit: exit)
        }
    }

    /// A dot that left is removed once its exit finishes, unless it is wanted again in the meantime, which clears
    /// `statusDot.exit`.
    private func springDot(_ badge: NSView, appearing: Bool, duration: Double, exit: DotExit? = nil) {
        badge.springOnStatusItem(appearing: appearing, motion: duration, fade: duration) { [weak self] in
            guard let self, let exit, self.statusDot.exit === exit else { return }
            self.statusDot.exit = nil
            exit.badge.removeFromSuperview()
        }
    }

    private func setIcon(_ image: NSImage, on button: NSStatusBarButton, fading duration: Double) {
        image.accessibilityDescription = Identity.name
        if duration > 0, let layer = button.layer {
            let transition = CATransition()
            transition.type = .fade
            transition.duration = duration
            layer.add(transition, forKey: "icon")
        }
        statusCount.icon = image
    }
}

/// The dot on the status item (`showStatusDot`), and the timer that wakes it when a folder's
/// failure outlasts its grace (`folderReadChanged`).
@MainActor
final class StatusDot {
    var badge: NSView?
    /// The disc inside the outline, coloured for what the dot says.
    var fill: NSView?
    /// Replacing or clearing it cancels the removal of the dot on its way out.
    var exit: DotExit?
    var graceEnds: Timer?
}

final class DotExit {
    let badge: NSView
    init(_ badge: NSView) { self.badge = badge }
}
