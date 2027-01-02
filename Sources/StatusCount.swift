import AppKit

/// The number beside the menu bar icon, and the room it takes. The item widens to its left, and the icon and the number move
/// over together: macOS shows an item's new width some frames late, so a number held at the right edge would swing.
@MainActor
final class StatusCount {
    private static let gap: CGFloat = 5
    /// What a label keeps clear on each side of its text.
    private static let labelInset: CGFloat = 2
    private static let perceptualDuration = 0.3

    private(set) var count = 0
    /// What the button shows, before the room beside it.
    var icon: NSImage? { didSet { drawIcon() } }
    private weak var item: NSStatusItem?
    /// The button's width around the icon alone.
    private var iconWidth: CGFloat?
    /// The numbers on the button, those on their way out too.
    private var numbers: [Int: NSTextField] = [:]
    private var shownRoom: CGFloat = 0
    private lazy var room = Tween(initial: 0) { [weak self] in self?.setRoom($0) }

    /// The part of the button around the icon.
    func iconArea(in button: NSStatusBarButton) -> NSRect {
        NSRect(x: 0, y: 0, width: iconWidth ?? button.bounds.width, height: button.bounds.height)
    }

    func show(_ count: Int, on item: NSStatusItem?) {
        if item !== self.item { start(on: item) }
        guard let button = item?.button, count != self.count else { return }
        self.count = count
        button.setAccessibilityLabel(count == 0 ? Identity.name : "\(Identity.name), \(WaitingComment.heading(count))")
        let motion = Self.perceptualDuration * Settings.shared.motionScale, fade = Self.perceptualDuration * Settings.shared.fadeScale
        if iconWidth == nil { iconWidth = button.bounds.width }
        for (old, number) in numbers where old != count {
            number.springOnStatusItem(appearing: false, motion: motion, fade: fade) { [weak self] in self?.left(old) }
        }
        guard count > 0 else {
            // Without motion the item closes up once the number has faded.
            if motion > 0 { room.animate(to: 0, duration: motion, bounce: 0) }
            return
        }
        let number = numbers[count] ?? add(count, to: button)
        room.animate(to: Self.gap + number.frame.width - Self.labelInset * 2, duration: motion, bounce: 0)
        number.springOnStatusItem(appearing: true, motion: motion, fade: fade)
    }

    private func start(on item: NSStatusItem?) {
        room.stop()
        room = Tween(initial: 0) { [weak self] in self?.setRoom($0) }
        self.item = item
        (numbers, count, iconWidth, shownRoom) = ([:], 0, nil, 0)
    }

    private func left(_ old: Int) {
        guard old != count else { return }
        numbers.removeValue(forKey: old)?.removeFromSuperview()
        if count == 0, numbers.isEmpty, room.value > 0, Settings.shared.motionScale == 0 { room.set(0) }
    }

    /// A label, which macOS draws at the weight of the clock. The same text in a template image comes out thinner.
    private func add(_ count: Int, to button: NSStatusBarButton) -> NSTextField {
        let font = NSFont.menuBarFont(ofSize: 0), area = iconArea(in: button)
        let number = NSTextField(labelWithString: "\(count)")
        number.font = font
        number.sizeToFit()
        number.frame.size.width = number.frame.width.rounded(.up)
        let baseline = Self.baseline(of: font, in: area.height)
        let fromTop = area.height - baseline - number.firstBaselineOffsetFromTop
        let iconEnd = (area.width + (icon?.size.width ?? 0)) / 2
        number.setFrameOrigin(NSPoint(x: iconEnd + Self.gap - Self.labelInset, y: button.isFlipped ? fromTop : area.height - fromTop - number.frame.height))
        number.autoresizingMask = .maxXMargin
        number.setAccessibilityElement(false)
        number.wantsLayer = true
        button.addSubview(number)
        number.hideOnStatusItem(small: Settings.shared.motionScale > 0)
        numbers[count] = number
        return number
    }

    /// In whole points, where macOS keeps the item's edge.
    private func setRoom(_ value: CGFloat) {
        let whole = value.rounded()
        guard whole != shownRoom, let item, let iconWidth else { return }
        shownRoom = whole
        item.length = whole == 0 ? NSStatusItem.squareLength : iconWidth + whole
        drawIcon()
    }

    /// The button centres its image, so the room is part of the image.
    private func drawIcon() {
        guard let button = item?.button, let icon else { return }
        guard shownRoom > 0 else { return button.image = icon }
        let image = NSImage(size: NSSize(width: icon.size.width + shownRoom, height: icon.size.height), flipped: false) { _ in
            icon.draw(in: NSRect(origin: .zero, size: icon.size))
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = icon.accessibilityDescription
        button.image = image
    }

    /// Above the bottom of the item, where macOS puts a title of its own.
    static func baseline(of font: NSFont, in height: CGFloat) -> CGFloat { ((height - font.capHeight) / 2).rounded(.up) }
}

extension NSView {
    private var smallOnStatusItem: CATransform3D { .scale(0.3, about: CGPoint(x: bounds.midX, y: bounds.midY)) }

    func hideOnStatusItem(small: Bool) {
        layer?.opacity = 0
        if small { layer?.transform = smallOnStatusItem }
    }

    /// Springs a part of the status item in or out from wherever it is drawn now, so one wanted again on its way out turns
    /// back. `gone` runs once it is out of sight. Without `motion` it fades where it is.
    func springOnStatusItem(appearing: Bool, motion: Double, fade: Double, gone: (() -> Void)? = nil) {
        guard let layer else { return }
        let shown = layer.presentation() ?? layer
        let fromOpacity = shown.opacity, fromTransform = shown.transform
        let toOpacity: Float = appearing ? 1 : 0
        let toTransform = appearing || motion == 0 ? CATransform3DIdentity : smallOnStatusItem
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if let gone { CATransaction.setCompletionBlock(gone) }
        layer.removeAnimation(forKey: "scale")
        layer.removeAnimation(forKey: "fade")
        layer.opacity = toOpacity
        layer.transform = toTransform
        if motion > 0 {
            let scale = CASpringAnimation(perceptualDuration: motion, bounce: appearing ? 0.3 : 0)
            scale.keyPath = "transform"
            scale.fromValue = fromTransform
            scale.toValue = toTransform
            scale.duration = scale.settlingDuration
            layer.add(scale, forKey: "scale")
        }
        if fade > 0 {
            let spring = CASpringAnimation(perceptualDuration: appearing ? fade / 2 : fade, bounce: 0)
            spring.keyPath = "opacity"
            spring.fromValue = fromOpacity
            spring.toValue = toOpacity
            spring.duration = spring.settlingDuration
            layer.add(spring, forKey: "fade")
        }
        CATransaction.commit()
    }
}
