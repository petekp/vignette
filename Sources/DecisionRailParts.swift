import AppKit
import SwiftUI

/// What one part of the rail shows. The part draws again only when this changes.
@MainActor
final class RailPartState<Value: Equatable>: ObservableObject {
    @Published private(set) var value: Value

    init(_ value: Value) { self.value = value }

    func show(_ next: Value) { if next != value { value = next } }
}

/// One part of the rail, laid out at its whole height from the top of a view that never changes size, so a move of the
/// rail lays nothing out again. What it is in uncovers it.
final class RailPartHost<Content: View>: NSHostingView<RailPartRoot<Content>> {
    /// Taller than any screen.
    private static var height: CGFloat { 4000 }

    init(_ content: Content, onHeight: @escaping (CGFloat) -> Void = { _ in }) {
        super.init(rootView: RailPartRoot(content: content, onHeight: onHeight))
        sizingOptions = []
        safeAreaRegions = []
        frame = NSRect(x: 0, y: 0, width: DecisionRailView.cardWidth, height: Self.height)
    }

    @available(*, unavailable)
    required init(rootView: RailPartRoot<Content>) { fatalError("not used") }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }
}

struct RailPartRoot<Content: View>: View {
    let content: Content
    let onHeight: (CGFloat) -> Void

    var body: some View {
        content
            .frame(width: DecisionRailView.cardWidth)
            .fixedSize(horizontal: false, vertical: true)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { onHeight($0) }
            .frame(minHeight: 0, maxHeight: .infinity, alignment: .top)
    }
}

/// Holds a part of the rail, from its top down.
class RailBox: NSView {
    init(clips: Bool = false) {
        super.init(frame: .zero)
        wantsLayer = true
        autoresizesSubviews = false
        clipsToBounds = clips
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    override var isFlipped: Bool { true }
}

/// A rounded rectangle's fill and edge.
final class RailFace: RailBox {
    struct Look: Equatable {
        var fill: Color
        var edge: Color
        var lineWidth: CGFloat
        var opacity: Double = 1
    }

    private var look: Look?

    init(cornerRadius: CGFloat) {
        super.init()
        layer?.cornerRadius = cornerRadius
        layer?.cornerCurve = .continuous
        setAccessibilityElement(false)
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    /// Goes to `look` over `duration` from how it is drawn now.
    func show(_ look: Look, duration: Double = 0) {
        guard look != self.look else { return }
        self.look = look
        draw(duration: duration)
    }

    private func draw(duration: Double) {
        guard let look, let layer else { return }
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer.fade("backgroundColor", to: NSColor(look.fill.opacity(look.opacity)).cgColor, duration: duration)
            layer.fade("borderColor", to: NSColor(look.edge.opacity(look.opacity)).cgColor, duration: duration)
        }
        layer.fade("borderWidth", to: look.lineWidth, duration: duration)
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        draw(duration: 0)
    }
}

extension CALayer {
    /// Goes to `value` over `duration` from how it is drawn now.
    func fade(_ key: String, to value: Any, duration: Double) {
        let drawn = (presentation() ?? self).value(forKey: key)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        setValue(value, forKey: key)
        removeAnimation(forKey: key)
        guard duration > 0, let drawn else { return }
        let spring = CASpringAnimation(perceptualDuration: duration, bounce: 0)
        spring.keyPath = key
        spring.fromValue = drawn
        spring.duration = spring.settlingDuration
        add(spring, forKey: key)
    }
}

/// The rail's shadow in two pieces, so the lower one moves down as the rail grows and neither is drawn again.
final class RailShadow: RailBox {
    /// Where the upper piece ends, past the rail's corners and the blur.
    static let cut: CGFloat = 70
    private static let reach: CGFloat = 48
    private static let tall: CGFloat = 4000

    let upper = CALayer()
    let lower = CALayer()
    /// The lower piece's shape, whose foot is the rail's.
    let lowerShape = CALayer()

    init() {
        super.init()
        setAccessibilityElement(false)
        let upperShape = CALayer(), width = DecisionRailView.width
        for shape in [upperShape, lowerShape] {
            shape.anchorPoint = .zero
            shape.shadowColor = .black
            shape.shadowOpacity = 0.3
            shape.shadowRadius = 14
            shape.shadowOffset = CGSize(width: 0, height: 6)
        }
        for (piece, shape, top) in [(upper, upperShape, 0), (lower, lowerShape, -Self.tall)] {
            let rail = CGRect(x: 0, y: top, width: width, height: Self.tall), outline = DecisionRailView.shape.path(in: rail).cgPath
            shape.shadowPath = outline
            // The glass blurs what is under it, so no shadow is there.
            let outside = CGMutablePath(), mask = CAShapeLayer()
            outside.addRect(rail.insetBy(dx: -Self.reach, dy: -Self.reach))
            outside.addPath(outline)
            mask.path = outside
            mask.fillRule = .evenOdd
            shape.mask = mask
            piece.anchorPoint = .zero
            piece.masksToBounds = true
            piece.addSublayer(shape)
            layer?.addSublayer(piece)
        }
        upper.frame = CGRect(x: -Self.reach, y: -Self.reach, width: width + 2 * Self.reach, height: Self.reach + Self.cut)
        upperShape.position = CGPoint(x: Self.reach, y: Self.reach)
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func fit(height: CGFloat) {
        lower.frame = CGRect(x: -Self.reach, y: Self.cut, width: DecisionRailView.width + 2 * Self.reach, height: max(0, height - Self.cut) + Self.reach)
        lowerShape.position = CGPoint(x: Self.reach, y: height - Self.cut)
    }
}

/// The rail's surface, as tall as the rail gets on its way. The rail's edge cuts it.
struct RailGlass: View {
    var body: some View {
        Rectangle().fill(.ultraThinMaterial)
            .overlay(GlassShadeFill(Rectangle(), atLeast: 0.8, light: 0.965))
    }
}
