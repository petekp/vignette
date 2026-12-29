import AppKit
import SwiftUI

/// What the session control shows, in a live comment and in the annotator's message field: the
/// agent's logo, a name and a chevron, with no box. Under the pointer and while its menu is open, the
/// name and the chevron gain contrast. A press shrinks it and darkens it, logo included.
/// Its menu runs its own event loop, where a change the app draws itself jumps instead of animating.
/// So each look is a copy of the control over the one at rest, faded in by a layer animation that is
/// committed before the menu opens and that the window server runs.
final class SessionControlFace: NSView {
    enum Look {
        case rest
        /// The name and the chevron alone, at the contrast they have under the pointer.
        case lit
        /// The whole control in black, which darkens what it covers without letting the glass through.
        case shade

        var name: NSColor {
            switch self {
            case .rest: Self.name.rest
            case .lit: Self.name.lit
            case .shade: .black
            }
        }

        var chevron: NSColor {
            switch self {
            case .rest: Self.chevron.rest
            case .lit: Self.chevron.lit
            case .shade: .black
            }
        }

        private static let name = (rest: ink(dark: 0.8, light: 0.75), lit: ink(dark: 1, light: 0.95))
        private static let chevron = (rest: ink(dark: 0.62, light: 0.56), lit: ink(dark: 0.95, light: 0.85))

        /// White over a dark appearance and black over a light one.
        private static func ink(dark: CGFloat, light: CGFloat) -> NSColor {
            NSColor(name: nil) { appearance in
                let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
                return isDark ? NSColor(white: 1, alpha: dark) : NSColor(white: 0, alpha: light)
            }
        }
    }

    static let pressedScale: CGFloat = 0.95
    private static let pressedShade: Float = 0.28
    private static let hoverDuration = 0.12
    /// A press goes down for this long, and then the menu has it and the control springs back.
    private static let pressDuration = 0.1
    private static let releaseDuration = 0.3
    private static let releaseBounce = 0.3
    private static let framesPerSecond = 120.0

    private let makeCopy: (Look) -> NSView
    let rest: NSView
    /// Made the first time the pointer or a menu needs them.
    private var lit: NSView?
    private var shade: NSView?
    var copies: [NSView] { [rest, lit, shade].compactMap(\.self) }
    private var hovered = false
    private var menuIsOpen = false

    init(makeCopy: @escaping (Look) -> NSView) {
        self.makeCopy = makeCopy
        rest = makeCopy(.rest)
        super.init(frame: .zero)
        wantsLayer = true
        add(rest)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override var isFlipped: Bool { true }

    /// The control round it takes the presses.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func set(hovered: Bool) {
        guard hovered != self.hovered else { return }
        self.hovered = hovered
        showContrast()
    }

    /// Call it with true just before the menu's event loop and with false after it.
    func showMenu(open: Bool) {
        guard open != menuIsOpen else { return }
        menuIsOpen = open
        showContrast()
        if open { press() }
        CATransaction.flush()
    }

    private func showContrast() {
        let isLit = hovered || menuIsOpen
        guard isLit || lit != nil else { return }
        let view = lit ?? add(makeCopy(.lit), opacity: 0)
        lit = view
        if let layer = view.layer { fade(layer, to: isLit ? 1 : 0) }
    }

    private func press() {
        let motion = Settings.shared.motionScale
        guard motion > 0, let layer else { return }
        let shade = shade ?? add(makeCopy(.shade), opacity: 0)
        self.shade = shade
        let down = Self.pressDuration * motion
        let pressing = Spring(duration: down), releasing = Spring(duration: Self.releaseDuration * motion, bounce: Self.releaseBounce)
        let length = down + releasing.settlingDuration
        let reached = pressing.value(target: 1.0, time: down), speed = pressing.velocity(target: 1.0, time: down)
        var depths: [Double] = stride(from: 0, through: length, by: 1 / Self.framesPerSecond).map { time in
            guard time >= down else { return pressing.value(target: 1.0, time: time) }
            return reached + releasing.value(target: -reached, initialVelocity: speed, time: time - down)
        }
        depths.append(0)
        let middle = CGPoint(x: bounds.midX, y: bounds.midY)
        let scales = depths.map { depth -> CATransform3D in
            let scale = 1 - (1 - Self.pressedScale) * depth
            let scaled = CATransform3DScale(CATransform3DMakeTranslation(middle.x, middle.y, 0), scale, scale, 1)
            return CATransform3DTranslate(scaled, -middle.x, -middle.y, 0)
        }
        play(scales, "sublayerTransform", for: length, on: layer)
        if let shadeLayer = shade.layer { play(depths.map { max(0, Float($0)) * Self.pressedShade }, "opacity", for: length, on: shadeLayer) }
    }

    private func play(_ values: [Any], _ keyPath: String, for duration: Double, on layer: CALayer) {
        let animation = CAKeyframeAnimation(keyPath: keyPath)
        animation.values = values
        animation.duration = duration
        layer.add(animation, forKey: "press")
    }

    @discardableResult private func add(_ copy: NSView, opacity: Float = 1) -> NSView {
        copy.wantsLayer = true
        copy.frame = bounds
        copy.autoresizingMask = [.width, .height]
        copy.setAccessibilityElement(false)
        addSubview(copy)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        copy.layer?.opacity = opacity
        CATransaction.commit()
        return copy
    }

    /// Each spring is added to the ones still running, so one that turns around does not jump.
    private func fade(_ layer: CALayer, to target: Float) {
        let from = layer.opacity
        guard from != target else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.opacity = target
        let duration = Self.hoverDuration * Settings.shared.motionScale
        if duration > 0 {
            let spring = CASpringAnimation(perceptualDuration: duration, bounce: 0)
            spring.keyPath = "opacity"
            spring.isAdditive = true
            spring.fromValue = from - target
            spring.toValue = 0
            spring.duration = spring.settlingDuration
            layer.add(spring, forKey: nil)
        }
        CATransaction.commit()
    }
}
