import AppKit
import QuartzCore

/// The comment field in the demo, drawn small for the small Mac it is on. Live ink's own field is a
/// popover of macOS's that cannot be made smaller, so this one is drawn here from live ink's parts:
/// half `NoteLayout.width`, `NoteContent.sendPlaceholder`, the system's label colours, and the thinking
/// light's lap. It has one row, the words with Return beside them: it shows no target, since the demo's
/// comments go nowhere. Its words are larger than half live ink's so they stay legible. It never takes a
/// click or a key.
@MainActor
final class InkDemoField {
    static let width = NoteLayout.width / 2
    static let wordsSize: CGFloat = 10.5
    static let labelSize: CGFloat = 8.5
    /// Small enough that the arrow fits between the corners on the field's short sides.
    static let corner: CGFloat = 6.5
    static let inset: CGFloat = 6
    static let top: CGFloat = 6.5
    static let lineHeight: CGFloat = 13
    static var height: CGFloat { top + lineHeight + top }
    private static let returnWidth: CGFloat = 12
    /// How far the arrow reaches from the field's side toward its pin.
    static let arrow: CGFloat = 6.4
    static var size: CGSize { CGSize(width: width, height: height) }
    private static let caretBlink: Double = 1.9

    let layer = CALayer()
    private let body = CAShapeLayer()
    private let words = CATextLayer()
    private let caret = CALayer()
    private let returnKey = CATextLayer()
    private let rim = CAGradientLayer()
    private let rimMask = CAShapeLayer()
    /// Holds the rim light inside the field's outline, as live ink's rim light lies inside its field.
    private let rimHolder = CALayer()
    private let rimClip = CAShapeLayer()
    private var shownWords: String?
    private var dark: Bool?
    private var glassDark: Double?
    /// The arrow's point, where the field grows from as it opens.
    private var arrowPoint = CGPoint(x: -InkDemoField.arrow, y: InkDemoField.height / 2)
    /// Text layers not yet given their words. Each first draws in a frame of its own (`prepareNext`),
    /// not all together in the frame the field first opens.
    private var unwritten: [(layer: CATextLayer, words: String)]

    init() {
        unwritten = [(returnKey, "↩"), (words, NoteContent.sendPlaceholder)]
        layer.anchorPoint = .zero
        layer.bounds.size = CGSize(width: Self.width, height: Self.height)
        layer.actions = Self.still
        layer.opacity = 0
        body.shadowOpacity = 1
        body.shadowRadius = 10
        body.shadowOffset = CGSize(width: 0, height: 7)
        body.lineWidth = 0.5
        layer.addSublayer(body)
        for text in [words, returnKey] {
            text.contentsScale = 2
            text.actions = Self.still
            text.truncationMode = .end
            layer.addSublayer(text)
        }
        for part in [caret, rimHolder] { part.actions = Self.still; layer.addSublayer(part) }
        rim.actions = Self.still
        rimHolder.addSublayer(rim)
        rimHolder.mask = rimClip
        caret.backgroundColor = NSColor.controlAccentColor.cgColor
        rim.type = .conic
        rim.mask = rimMask
        rimMask.fillColor = nil
        rimMask.strokeColor = CGColor(gray: 0, alpha: 1)
        rimMask.lineWidth = 3
        layout()
    }

    private static let still: [String: CAAction] = ["position": NSNull(), "bounds": NSNull(), "opacity": NSNull(), "transform": NSNull(),
                                                     "contents": NSNull(), "string": NSNull(), "hidden": NSNull(), "frame": NSNull(),
                                                     "foregroundColor": NSNull(), "backgroundColor": NSNull(), "endPoint": NSNull(),
                                                     "startPoint": NSNull(), "path": NSNull(), "colors": NSNull(), "fillColor": NSNull()]

    /// What the field shows at one moment of a comment.
    struct State {
        var words: String
        /// The share of the way it has opened and how far it has gone, each 0 to 1.
        var open: Double
        var leaving: Double
        /// 0 while the person types, 1 once Return has sent it.
        var settled: Double
        var thinking: Bool
        var time: TimeInterval
        var typing: Bool
    }

    /// Puts the field with its top left at `origin`, hung on `edge` of its pin: its arrow is on the side
    /// facing the pin, `tip` along that side from its top or left, clamped clear of the corners.
    func place(at origin: CGPoint, edge: PopoverPlace.Edge, tip: CGFloat) {
        layer.position = origin
        let across = edge == .right || edge == .left ? Self.height : Self.width, a = Self.arrow
        let tip = min(max(tip, Self.corner + a), across - Self.corner - a)
        arrowPoint = switch edge {
        case .right: CGPoint(x: -a, y: tip)
        case .left: CGPoint(x: Self.width + a, y: tip)
        case .above: CGPoint(x: tip, y: Self.height + a)
        case .below: CGPoint(x: tip, y: -a)
        }
        let path = Self.outline(edge: edge, tip: tip)
        body.path = path
        body.shadowPath = path
        rimMask.path = path
        rimClip.path = path
    }

    /// Draws one more part of the field for the first time while it is still closed: its colours, then
    /// each text layer. Returns false once every part has drawn, so its first opening draws nothing new.
    func prepareNext(dark: Bool) -> Bool {
        if isUnpainted(dark: dark) {
            paint(dark: dark)
            return true
        }
        guard !unwritten.isEmpty else { return false }
        let next = unwritten.removeFirst()
        next.layer.string = next.words
        return true
    }

    func show(_ state: State, dark: Bool, motion: Bool) {
        if isUnpainted(dark: dark) { paint(dark: dark) }
        unwritten.forEach { $0.layer.string = $0.words }
        unwritten = []
        let opening = InkDemoScript.easeOut(state.open)
        layer.opacity = Float(opening * (1 - state.leaving))
        let scale = motion ? 0.96 + 0.04 * opening : 1
        // Opens from the arrow's end, so the field grows out of its pin.
        let anchor = arrowPoint
        var grow = CATransform3DMakeTranslation(anchor.x, anchor.y, 0)
        grow = CATransform3DScale(grow, scale, scale, 1)
        layer.transform = CATransform3DTranslate(grow, -anchor.x, -anchor.y, 0)
        if state.words != shownWords {
            shownWords = state.words
            words.string = state.words.isEmpty ? NoteContent.sendPlaceholder : state.words
            words.foregroundColor = (state.words.isEmpty ? NSColor.placeholderTextColor : NSColor.labelColor).resolved(dark: dark)
            caret.frame.origin.x = Self.inset + (state.words.isEmpty ? 0 : Self.wordsWidth(of: state.words) + 0.5)
        }
        words.opacity = Float(1 - 0.45 * state.settled)
        returnKey.opacity = Float(1 - state.settled)
        let blinkOn = (state.time * Self.caretBlink).truncatingRemainder(dividingBy: 1) < 0.5
        caret.isHidden = state.settled > 0 || !(state.typing || blinkOn || !motion)
        rim.opacity = state.thinking ? Float(Settings.shared.data.ui.thinkingRimBrightness) : 0
        if state.thinking {
            let lap = RimLight.beatsPerLap * LiveMarksLayer.thinkingPeriod
            let angle = motion ? state.time / lap * 2 * .pi : 0
            rim.endPoint = CGPoint(x: 0.5 + cos(angle) * 0.5, y: 0.5 + sin(angle) * 0.5)
        }
    }

    private func layout() {
        words.frame = CGRect(x: Self.inset, y: Self.top, width: Self.width - 2 * Self.inset - Self.returnWidth - 4, height: Self.lineHeight)
        words.font = NSFont.systemFont(ofSize: Self.wordsSize)
        words.fontSize = Self.wordsSize
        caret.frame = CGRect(x: Self.inset, y: Self.top + 1, width: 1.2, height: 11)
        returnKey.font = NSFont.systemFont(ofSize: Self.labelSize, weight: .medium)
        returnKey.fontSize = Self.labelSize
        returnKey.alignmentMode = .right
        returnKey.frame = CGRect(x: Self.width - Self.inset - Self.returnWidth, y: Self.top + 1.5, width: Self.returnWidth, height: Self.lineHeight)
        rimHolder.frame = CGRect(origin: .zero, size: Self.size)
        rimClip.frame = rimHolder.bounds
        rim.frame = rimHolder.bounds.insetBy(dx: -Self.arrow, dy: -Self.arrow)
        rim.startPoint = CGPoint(x: 0.5, y: 0.5)
        rimMask.frame = CGRect(x: Self.arrow, y: Self.arrow, width: Self.width, height: Self.height)
    }

    private func isUnpainted(dark: Bool) -> Bool {
        dark != self.dark || Settings.shared.data.ui.glassDark != glassDark
    }

    private func paint(dark: Bool) {
        let strength = Settings.shared.data.ui.glassDark
        self.dark = dark
        glassDark = strength
        shownWords = nil
        let glass = dark ? SRGB(red: 0.173, green: 0.173, blue: 0.184) : SRGB(red: 0.969, green: 0.969, blue: 0.976)
        body.fillColor = GlassShade.over(glass, strength: strength, dark: dark).cgColor
        body.strokeColor = dark ? CGColor(gray: 1, alpha: 0.16) : CGColor(gray: 0, alpha: 0.18)
        body.shadowColor = CGColor(gray: 0, alpha: 0.3)
        returnKey.foregroundColor = NSColor.secondaryLabelColor.resolved(dark: dark)
        // White light on a dark field, the ink's ice blue on a light one, as live ink's thinking light.
        let ice = SRGB(hex: Settings.shared.data.ui.inkGelLight)?.cgColor ?? CGColor(srgbRed: 0, green: 0.52, blue: 1, alpha: 1)
        let light = dark ? CGColor(gray: 1, alpha: 0.95) : ice
        let clear = light.copy(alpha: 0) ?? CGColor(gray: 1, alpha: 0)
        rim.colors = [clear, light, clear, clear]
        rim.locations = [0, 0.033, 0.067, 1]
    }

    private static func wordsWidth(of words: String) -> CGFloat {
        ceil((words as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: wordsSize)]).width)
    }

    /// The field's body with its arrow on the side facing its pin, pointing back at the pin.
    private static func outline(edge: PopoverPlace.Edge, tip: CGFloat) -> CGPath {
        let w = width, h = height, r = corner, a = arrow
        let path = CGMutablePath()
        func arrowhead(_ points: [(CGFloat, CGFloat)]) { for (x, y) in points { path.addLine(to: CGPoint(x: x, y: y)) } }
        path.move(to: CGPoint(x: r, y: 0))
        if edge == .below { arrowhead([(tip - a, 0), (tip, -a), (tip + a, 0)]) }
        path.addArc(tangent1End: CGPoint(x: w, y: 0), tangent2End: CGPoint(x: w, y: h), radius: r)
        if edge == .left { arrowhead([(w, tip - a), (w + a, tip), (w, tip + a)]) }
        path.addArc(tangent1End: CGPoint(x: w, y: h), tangent2End: CGPoint(x: 0, y: h), radius: r)
        if edge == .above { arrowhead([(tip + a, h), (tip, h + a), (tip - a, h)]) }
        path.addArc(tangent1End: CGPoint(x: 0, y: h), tangent2End: CGPoint(x: 0, y: 0), radius: r)
        if edge == .right { arrowhead([(0, tip + a), (-a, tip), (0, tip - a)]) }
        path.addArc(tangent1End: CGPoint(x: 0, y: 0), tangent2End: CGPoint(x: w, y: 0), radius: r)
        path.closeSubpath()
        return path
    }
}

extension NSColor {
    /// The colour as it draws in a light or a dark appearance.
    func resolved(dark: Bool) -> CGColor {
        var color = CGColor(gray: 0, alpha: 1)
        (NSAppearance(named: dark ? .darkAqua : .aqua) ?? NSAppearance.currentDrawing()).performAsCurrentDrawingAppearance { color = cgColor }
        return color
    }
}
