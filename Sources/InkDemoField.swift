import AppKit
import QuartzCore

/// The comment field in the demo, drawn small for the small Mac it is on. It is drawn from live ink's parts:
/// half `NoteLayout.width`, `NoteContent.sendPlaceholder`, the system's label colours, and the popover's own outline
/// (`PopoverOutline`) at half size. It has one row, the words with Return beside them: it shows no target, since the demo's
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
    static let arrow: CGFloat = 5.5
    /// How far the field's side stays from what it hangs from.
    static let away: CGFloat = 6
    static var size: CGSize { CGSize(width: width, height: height) }
    private static let caretBlink: Double = 1.9

    let layer = CALayer()
    private let body = CAShapeLayer()
    private let light = PopoverLight(Settings.shared.data.ui.pinStyle.personColor)
    private let words = CATextLayer()
    private let caret = CALayer()
    private let returnKey = CATextLayer()
    /// What is written on the field, cut to its outline while that moves.
    private let written = CALayer()
    private let shownPart = PopoverCut()
    private var shownWords: String?
    private var dark: Bool?
    private var glassDark: Double?
    private var hung: (side: PinPopoverPlace.Side, tip: CGFloat)?
    private var shares: PopoverShares?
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
        layer.addSublayer(light)
        for text in [words, returnKey] {
            text.contentsScale = 2
            text.actions = Self.still
            text.truncationMode = .end
            written.addSublayer(text)
        }
        for part in [caret, written, light] { part.actions = Self.still }
        written.addSublayer(caret)
        layer.addSublayer(written)
        caret.backgroundColor = NSColor.controlAccentColor.cgColor
        layout()
    }

    private static let still: [String: CAAction] = ["position": NSNull(), "bounds": NSNull(), "opacity": NSNull(), "transform": NSNull(),
                                                     "contents": NSNull(), "string": NSNull(), "hidden": NSNull(), "frame": NSNull(),
                                                     "foregroundColor": NSNull(), "backgroundColor": NSNull(), "endPoint": NSNull(),
                                                     "startPoint": NSNull(), "path": NSNull(), "colors": NSNull(), "fillColor": NSNull()]

    /// What the field shows at one moment of a comment.
    struct State {
        var words: String
        var shares: PopoverShares
        var time: TimeInterval
        var typing: Bool
    }

    /// Puts the field with its top left at `origin`, hung on `edge` of its pin: its arrow is on the side
    /// facing the pin, `tip` along that side from its top or left, clamped clear of the corners.
    func place(at origin: CGPoint, edge: PopoverPlace.Edge, tip: CGFloat) {
        layer.position = origin
        let side: PinPopoverPlace.Side = switch edge {
        case .right: .right
        case .left: .left
        case .above: .over
        case .below: .under
        }
        let across = side.isBeside ? Self.height : Self.width, least = Self.corner + Self.arrow
        let tip = min(max(tip, least), across - least)
        guard hung?.side != side || hung?.tip != tip else { return }
        hung = (side, tip)
        shares = nil
    }

    func hide() {
        layer.opacity = 0
        shares = nil
    }

    /// Cuts the field to its outline, as far as it has grown out of its pin.
    private func cut(to next: PopoverShares) {
        guard let hung, next != shares else { return }
        shares = next
        // `PopoverOutline` is measured for a popover at full size.
        let double = PopoverOutline(side: hung.side, body: CGSize(width: Self.width * 2, height: Self.height * 2), along: hung.tip * 2,
                                    arrow: Self.arrow * 2, corner: Self.corner * 2)
        var half = CGAffineTransform(scaleX: 0.5, y: 0.5).translatedBy(x: -double.bodyInFrame.minX, y: -double.bodyInFrame.minY)
        let whole = double.path(next, thickness: Settings.shared.data.ui.popoverThickness), path = whole.copy(using: &half)
        let frame = double.frame(tip: .zero)
        light.setAffineTransform(half)
        light.follow(whole, from: CGPoint(x: -frame.minX, y: -frame.minY))
        light.fresh = min(max(1 - next.follow, 0), 1)
        body.path = path
        body.shadowPath = path
        // Drawn at half the size of a popover.
        shownPart.cut(to: path ?? whole, fade: PopoverEdgeFade(whole, of: double, margin: Self.inset * 2)?.moved(by: half))
        written.mask = next == .whole ? nil : shownPart
        written.opacity = Float(min(max(next.words, 0), 1))
        layer.opacity = Float(min(max(next.seen, 0), 1))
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
        cut(to: state.shares)
        if state.words != shownWords {
            shownWords = state.words
            words.string = state.words.isEmpty ? NoteContent.sendPlaceholder : state.words
            words.foregroundColor = (state.words.isEmpty ? NSColor.placeholderTextColor : NoteLayout.wordsColor).resolved(dark: dark)
            caret.frame.origin.x = Self.inset + (state.words.isEmpty ? 0 : Self.wordsWidth(of: state.words) + 0.5)
        }
        let blinkOn = (state.time * Self.caretBlink).truncatingRemainder(dividingBy: 1) < 0.5
        caret.isHidden = !(state.typing || blinkOn || !motion)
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
    }

    private static func wordsWidth(of words: String) -> CGFloat {
        ceil((words as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: wordsSize)]).width)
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
