import AppKit
import SwiftUI

/// The demo's chord keys and Return, under the small Mac's screen, drawn as layers so a press never
/// runs AppKit layout. Each key is `KeyboardKey` as the dark appearance draws it at 20 by 17 points,
/// on a plate of the page's dark colour so it reads in either look: it goes down at once, sunk and lit,
/// and springs back.
@MainActor
final class InkDemoKeys {
    let layer = CALayer()
    private let plate = CALayer()
    private var chord: [Key] = []
    private let enter: Key
    private var glyphs: [String] = []
    private var chordDown: [Bool] = []
    private var returnDown = false

    fileprivate static let keySize = CGSize(width: 20, height: 17)
    private static let spacing: CGFloat = 4
    private static let padding: CGFloat = 3
    private static let plateCorner: CGFloat = 8

    init() {
        enter = Key(glyph: "↩")
        layer.actions = Self.still
        plate.actions = Self.still
        plate.cornerRadius = Self.plateCorner
        plate.cornerCurve = .continuous
        plate.backgroundColor = CGColor(gray: CGFloat(InkDemoSky.skyColor) / 255, alpha: 1)
        layer.addSublayer(plate)
        plate.addSublayer(enter.layer)
    }

    /// Lays the keys out for the person's chord, centred across `width` points and `top` points down
    /// their view.
    func place(glyphs: [String], across width: CGFloat, top: CGFloat) {
        if glyphs != self.glyphs {
            self.glyphs = glyphs
            chord.forEach { $0.layer.removeFromSuperlayer() }
            chord = glyphs.map { Key(glyph: $0) }
            chord.forEach { plate.addSublayer($0.layer) }
            chordDown = chord.map { _ in false }
            chord.forEach { $0.show(down: false, animated: false) }
        }
        let keys = chord + [enter]
        let plateWidth = 2 * Self.padding + CGFloat(keys.count) * Self.keySize.width + CGFloat(keys.count - 1) * Self.spacing
        let height = 2 * Self.padding + Self.keySize.height
        plate.frame = CGRect(x: ((width - plateWidth) / 2).rounded(), y: top, width: plateWidth, height: height)
        for (index, key) in keys.enumerated() {
            let x = Self.padding + CGFloat(index) * (Self.keySize.width + Self.spacing)
            key.layer.bounds.size = Self.keySize
            key.layer.position = CGPoint(x: x + Self.keySize.width / 2, y: Self.padding + Self.keySize.height / 2)
        }
    }

    /// How many keys the chord has.
    var chordCount: Int { chord.count }

    /// Puts each of the chord's keys down or up, by `down`'s order; a key `down` leaves out is up.
    func set(chord down: [Bool], enter enterDown: Bool, animated: Bool = true) {
        for (index, key) in chord.enumerated() {
            let isDown = index < down.count && down[index]
            if isDown != chordDown[index] {
                chordDown[index] = isDown
                key.show(down: isDown, animated: animated)
            }
        }
        if enterDown != returnDown {
            returnDown = enterDown
            enter.show(down: enterDown, animated: animated)
        }
    }

    fileprivate static let still: [String: CAAction] = ["position": NSNull(), "bounds": NSNull(), "frame": NSNull(), "sublayers": NSNull(),
                                                        "transform": NSNull(), "opacity": NSNull(), "backgroundColor": NSNull(),
                                                        "shadowOpacity": NSNull(), "shadowRadius": NSNull(), "borderColor": NSNull(),
                                                        "contents": NSNull()]
}

/// One keycap: its glow, its cap with the cap's own shadow, its lit edge, and its symbol.
@MainActor
private final class Key {
    let layer = CALayer()
    /// SwiftUI's glow is the shadow of the whole cap: mostly its opaque edge, and faintly its
    /// translucent face. Two shadows give the same falloff.
    private let glow = CALayer()
    private let edgeGlow = CALayer()
    private let faceGlow = CALayer()
    private let cap = CALayer()
    private let edge = CALayer()
    private let symbol = CALayer()

    private static let corner: CGFloat = 5
    private static let edgeWidth: CGFloat = 1.5
    private static let glowRadius: CGFloat = 7
    private static let edgeGlowOpacity: Float = 0.8
    private static let faceGlowOpacity: Float = 0.25
    private static let capShadowOpacity: Float = 0.25
    /// How much darker the face is while the key is down, matched by eye to SwiftUI's
    /// `brightness(-0.08)` on this cap.
    private static let darkening: CGFloat = 0.15

    init(glyph: String) {
        let size = InkDemoKeys.keySize
        for part in [layer, glow, edgeGlow, faceGlow, cap, edge, symbol] {
            part.actions = InkDemoKeys.still
            part.frame = CGRect(origin: .zero, size: size)
        }
        let outline = CGPath(roundedRect: CGRect(origin: .zero, size: size).insetBy(dx: Self.edgeWidth / 2, dy: Self.edgeWidth / 2),
                             cornerWidth: Self.corner, cornerHeight: Self.corner, transform: nil)
        edgeGlow.shadowPath = outline.copy(strokingWithWidth: Self.edgeWidth, lineCap: .butt, lineJoin: .round, miterLimit: 10)
        edgeGlow.shadowOpacity = Self.edgeGlowOpacity
        faceGlow.shadowPath = CGPath(roundedRect: CGRect(origin: .zero, size: size), cornerWidth: Self.corner, cornerHeight: Self.corner, transform: nil)
        faceGlow.shadowOpacity = Self.faceGlowOpacity
        for part in [edgeGlow, faceGlow] {
            part.shadowOffset = .zero
            part.shadowRadius = Self.glowRadius
            glow.addSublayer(part)
        }
        for part in [cap, edge] {
            part.cornerRadius = Self.corner
            part.cornerCurve = .continuous
        }
        cap.shadowColor = CGColor(gray: 0, alpha: 1)
        cap.shadowRadius = 1
        edge.borderWidth = Self.edgeWidth
        symbol.contentsScale = 2
        symbol.contentsGravity = .center
        symbol.contents = Self.picture(of: glyph)
        for part in [glow, cap, edge, symbol] { layer.addSublayer(part) }
        show(down: false, animated: false)
    }

    /// Down: sunk a little and a shade darker, its shadow gone, its edge and glow lit in the ink's
    /// colour. It goes down at once and springs back up. The edge and the glow come and go by their
    /// layers' opacity, which Core Animation keeps between 0 and 1 as the spring overshoots, as SwiftUI
    /// keeps its own.
    func show(down: Bool, animated: Bool) {
        let motion = Settings.shared.motionScale
        let light = SRGB(hex: Settings.shared.data.ui.inkGelLight)?.cgColor ?? SRGB(hex: UITweaks().inkGelLight)?.cgColor
            ?? CGColor(srgbRed: 0, green: 0.52, blue: 1, alpha: 1)
        let spring = animated && motion > 0
            ? (down ? (duration: 0.06 * motion, bounce: 0.0) : (duration: 0.3 * motion, bounce: 0.4))
            : nil
        let moves = motion > 0 && down
        var press = CATransform3DMakeTranslation(0, moves ? 1 : 0, 0)
        press = CATransform3DScale(press, moves ? 0.95 : 1, moves ? 0.95 : 1, 1)
        edgeGlow.shadowColor = light
        faceGlow.shadowColor = light
        edge.borderColor = light
        change(layer, "transform", to: NSValue(caTransform3D: press), spring)
        change(cap, "backgroundColor", to: Self.capColor(down: down), spring)
        change(cap, "shadowOpacity", to: down ? 0 : Self.capShadowOpacity, spring)
        change(cap, "shadowOffset", to: NSValue(size: CGSize(width: 0, height: down ? 0 : 1)), spring)
        change(edge, "opacity", to: down ? 1 : 0, spring)
        change(glow, "opacity", to: down ? 1 : 0, spring)
    }

    private func change(_ part: CALayer, _ keyPath: String, to value: Any, _ spring: (duration: Double, bounce: Double)?) {
        let from = part.presentation()?.value(forKeyPath: keyPath)
        part.setValue(value, forKeyPath: keyPath)
        guard let spring, let from else { return }
        let animation = CASpringAnimation(perceptualDuration: spring.duration, bounce: spring.bounce)
        animation.keyPath = keyPath
        animation.fromValue = from
        animation.toValue = value
        part.add(animation, forKey: keyPath)
    }

    /// `controlColor` in the dark appearance, darker while the key is down.
    private static func capColor(down: Bool) -> CGColor {
        let color = NSColor.controlColor.resolved(dark: true)
        guard down, let rgb = NSColor(cgColor: color)?.usingColorSpace(.sRGB) else { return color }
        return CGColor(srgbRed: max(rgb.redComponent - darkening, 0), green: max(rgb.greenComponent - darkening, 0),
                       blue: max(rgb.blueComponent - darkening, 0), alpha: rgb.alphaComponent)
    }

    /// The symbol at 11 points, medium, in the dark appearance's secondary label colour, centred on
    /// the cap as SwiftUI centres a line of text.
    private static func picture(of glyph: String) -> NSImage {
        let size = InkDemoKeys.keySize
        let attributes: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 11, weight: .medium),
                                                         .foregroundColor: NSColor(cgColor: NSColor.secondaryLabelColor.resolved(dark: true)) ?? .secondaryLabelColor]
        let text = NSAttributedString(string: glyph, attributes: attributes)
        return NSImage(size: size, flipped: false) { rect in
            let line = text.size()
            text.draw(at: CGPoint(x: (rect.width - line.width) / 2, y: (rect.height - line.height) / 2))
            return true
        }
    }
}

/// The view under the demo's screen that holds its keys, outside the screen's rounded clip.
final class InkDemoKeysView: NSView {
    init() {
        super.init(frame: .zero)
        wantsLayer = true
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

struct InkDemoKeysCanvas: NSViewRepresentable {
    let view: InkDemoKeysView

    func makeNSView(context: Context) -> InkDemoKeysView { view }
    func updateNSView(_ nsView: InkDemoKeysView, context: Context) {}
}
