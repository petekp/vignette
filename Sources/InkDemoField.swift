import AppKit
import QuartzCore

/// The comment field in the demo, drawn small for the small Mac it is on. Live ink's own field is a
/// popover of macOS's that cannot be made smaller, so this one is drawn here from live ink's parts:
/// half `NoteLayout.width`, the session's logo and chevron, `NoteContent.sendPlaceholder`, the system's
/// label colours, and the thinking light's lap. Its words are larger than half live ink's so they stay
/// legible. It never takes a click or a key.
@MainActor
final class InkDemoField {
    static let width = NoteLayout.width / 2
    static let wordsSize: CGFloat = 10.5
    static let labelSize: CGFloat = 8.5
    static let corner: CGFloat = 8
    static let inset: CGFloat = 6
    static let top: CGFloat = 5.5
    static let lineHeight: CGFloat = 13
    static let rowHeight: CGFloat = 17
    static var height: CGFloat { top + lineHeight + 2 + rowHeight + top }
    /// How far the arrow reaches from the field's side toward its pin.
    static let arrow: CGFloat = 6.4
    /// The session the demo's comments go to.
    static let session = "star atlas"
    private static let caretBlink: Double = 1.9

    let layer = CALayer()
    private let body = CAShapeLayer()
    private let words = CATextLayer()
    private let caret = CALayer()
    private let pill = CALayer()
    private let logo = CALayer()
    private let sessionName = CATextLayer()
    private let chevron = CALayer()
    private let returnKey = CATextLayer()
    private let rim = CAGradientLayer()
    private let rimMask = CAShapeLayer()
    /// The agent whose logo the session wears.
    var agent = AgentClient.claude { didSet { paintLogo() } }
    private var shownWords: String?
    private var dark: Bool?
    /// Text layers not yet given their words. Each first draws in a frame of its own (`prepareNext`),
    /// not all together in the frame the field first opens.
    private var unwritten: [(layer: CATextLayer, words: String)]

    init() {
        unwritten = [(sessionName, Self.session), (returnKey, "↩"), (words, NoteContent.sendPlaceholder)]
        layer.anchorPoint = .zero
        layer.bounds.size = CGSize(width: Self.width, height: Self.height)
        layer.actions = Self.still
        layer.opacity = 0
        body.shadowOpacity = 1
        body.shadowRadius = 10
        body.shadowOffset = CGSize(width: 0, height: 7)
        body.lineWidth = 0.5
        layer.addSublayer(body)
        for text in [words, sessionName, returnKey] {
            text.contentsScale = 2
            text.actions = Self.still
            text.truncationMode = .end
            layer.addSublayer(text)
        }
        for part in [caret, pill, logo, chevron, rim] { part.actions = Self.still; layer.addSublayer(part) }
        caret.backgroundColor = NSColor.controlAccentColor.cgColor
        pill.cornerRadius = 4
        logo.contentsGravity = .resizeAspect
        chevron.contentsGravity = .resizeAspect
        rim.type = .conic
        rim.mask = rimMask
        rimMask.fillColor = nil
        rimMask.strokeColor = CGColor(gray: 0, alpha: 1)
        rimMask.lineWidth = 1.5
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

    /// Puts the field's arrow `tipY` down its left side, `tipY` clamped clear of the corners.
    func place(at origin: CGPoint, tipY: CGFloat) {
        layer.position = origin
        let tip = min(max(tipY, Self.corner + Self.arrow), Self.height - Self.corner - Self.arrow)
        let path = Self.outline(tipY: tip)
        body.path = path
        body.shadowPath = path
        rimMask.path = path
    }

    /// Draws one more part of the field for the first time while it is still closed: its colours, then
    /// each text layer. Returns false once every part has drawn, so its first opening draws nothing new.
    func prepareNext(dark: Bool) -> Bool {
        if dark != self.dark {
            paint(dark: dark)
            return true
        }
        guard !unwritten.isEmpty else { return false }
        let next = unwritten.removeFirst()
        next.layer.string = next.words
        return true
    }

    func show(_ state: State, dark: Bool, motion: Bool) {
        if dark != self.dark { paint(dark: dark) }
        unwritten.forEach { $0.layer.string = $0.words }
        unwritten = []
        let opening = InkDemoScript.easeOut(state.open)
        layer.opacity = Float(opening * (1 - state.leaving))
        let scale = motion ? 0.96 + 0.04 * opening : 1
        // Opens from the arrow's end, so the field grows out of its pin.
        let anchor = CGPoint(x: -Self.arrow, y: Self.height / 2)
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
        sessionName.opacity = Float(1 - 0.45 * state.settled)
        chevron.opacity = Float(1 - state.settled)
        returnKey.opacity = Float(1 - state.settled)
        pill.opacity = Float(1 - state.settled)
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
        words.frame = CGRect(x: Self.inset, y: Self.top, width: Self.width - 2 * Self.inset, height: Self.lineHeight)
        words.font = NSFont.systemFont(ofSize: Self.wordsSize)
        words.fontSize = Self.wordsSize
        caret.frame = CGRect(x: Self.inset, y: Self.top + 1, width: 1.2, height: 11)
        let rowY = Self.top + Self.lineHeight + 2
        let logoSide = Self.labelSize
        let font = NSFont.systemFont(ofSize: Self.labelSize, weight: .medium)
        let nameWidth = ceil((Self.session as NSString).size(withAttributes: [.font: font]).width)
        let pillHeight: CGFloat = 12, pad: CGFloat = 3
        let pillY = rowY + (Self.rowHeight - pillHeight) / 2
        pill.frame = CGRect(x: Self.inset - pad, y: pillY, width: pad + logoSide + 3 + nameWidth + 3 + 6 + pad, height: pillHeight)
        logo.frame = CGRect(x: Self.inset, y: pillY + (pillHeight - logoSide) / 2, width: logoSide, height: logoSide)
        paintLogo()
        sessionName.font = font
        sessionName.fontSize = Self.labelSize
        sessionName.frame = CGRect(x: logo.frame.maxX + 3, y: pillY + 1, width: nameWidth + 1, height: pillHeight)
        chevron.frame = CGRect(x: sessionName.frame.maxX + 2, y: pillY + 4, width: 6, height: 4)
        returnKey.font = font
        returnKey.fontSize = Self.labelSize
        returnKey.alignmentMode = .right
        returnKey.frame = CGRect(x: Self.width - Self.inset - 20, y: pillY + 1, width: 20, height: pillHeight)
        rim.frame = CGRect(x: -Self.arrow, y: 0, width: Self.width + Self.arrow, height: Self.height)
        rim.startPoint = CGPoint(x: 0.5, y: 0.5)
        rimMask.frame = CGRect(x: Self.arrow, y: 0, width: Self.width, height: Self.height)
    }

    private func paint(dark: Bool) {
        self.dark = dark
        paintLogo()
        shownWords = nil
        body.fillColor = dark ? CGColor(srgbRed: 0.173, green: 0.173, blue: 0.184, alpha: 1) : CGColor(srgbRed: 0.969, green: 0.969, blue: 0.976, alpha: 1)
        body.strokeColor = dark ? CGColor(gray: 1, alpha: 0.16) : CGColor(gray: 0, alpha: 0.18)
        body.shadowColor = CGColor(gray: 0, alpha: 0.3)
        sessionName.foregroundColor = NSColor.labelColor.resolved(dark: dark)
        returnKey.foregroundColor = NSColor.secondaryLabelColor.resolved(dark: dark)
        pill.backgroundColor = NSColor.labelColor.withAlphaComponent(0.07).resolved(dark: dark)
        let symbol = NSImage(systemSymbolName: "chevron.down", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 6, weight: .semibold))
        chevron.contents = symbol.flatMap { Self.tinted($0, NSColor.secondaryLabelColor.resolved(dark: dark)) }
        // White light on a dark field, the ink's ice blue on a light one, as live ink's thinking light.
        let ice = SRGB(hex: Settings.shared.data.ui.inkGelLight)?.cgColor ?? CGColor(srgbRed: 0, green: 0.52, blue: 1, alpha: 1)
        let light = dark ? CGColor(gray: 1, alpha: 0.95) : ice
        let clear = light.copy(alpha: 0) ?? CGColor(gray: 1, alpha: 0)
        rim.colors = [clear, light, clear, clear]
        rim.locations = [0, 0.033, 0.067, 1]
    }

    /// A one-colour logo, as Codex's, is a template image: it takes the label colour, as in a menu.
    private func paintLogo() {
        guard let image = Agent.logo(for: agent.rawValue) else { return logo.contents = nil }
        guard image.isTemplate, let sized = image.copy() as? NSImage else { return logo.contents = image }
        let fit = Self.labelSize / max(image.size.width, image.size.height, 1)
        sized.size = CGSize(width: image.size.width * fit, height: image.size.height * fit)
        logo.contents = Self.tinted(sized, NSColor.labelColor.resolved(dark: dark ?? false))
    }

    private static func wordsWidth(of words: String) -> CGFloat {
        ceil((words as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: wordsSize)]).width)
    }

    private static func tinted(_ image: NSImage, _ color: CGColor) -> CGImage? {
        let size = image.size
        let tinted = NSImage(size: size, flipped: false) { rect in
            image.draw(in: rect)
            NSColor(cgColor: color)?.set()
            rect.fill(using: .sourceAtop)
            return true
        }
        return tinted.cgImage(forProposedRect: nil, context: nil, hints: [.ctm: AffineTransform(scale: 2)])
    }

    /// The field's body with its arrow on the left, pointing back at the pin.
    private static func outline(tipY: CGFloat) -> CGPath {
        let w = width, h = height, r = corner, a = arrow
        let path = CGMutablePath()
        path.move(to: CGPoint(x: r, y: 0))
        path.addArc(tangent1End: CGPoint(x: w, y: 0), tangent2End: CGPoint(x: w, y: h), radius: r)
        path.addArc(tangent1End: CGPoint(x: w, y: h), tangent2End: CGPoint(x: 0, y: h), radius: r)
        path.addArc(tangent1End: CGPoint(x: 0, y: h), tangent2End: CGPoint(x: 0, y: 0), radius: r)
        path.addLine(to: CGPoint(x: 0, y: tipY + a))
        path.addLine(to: CGPoint(x: -a, y: tipY))
        path.addLine(to: CGPoint(x: 0, y: tipY - a))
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
