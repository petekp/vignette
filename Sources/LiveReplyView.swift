import AppKit

/// What a reply's popover shows, as a conversation that carries on in the note the person typed in:
/// their question where they typed it, then who answers, in the row where the note's target was, then
/// the answer's words. The note hands over to it unseen, so the two share `NoteLayout`. Measured here
/// without a view, so the layout knows the body's size, and drawn by `ReplyView` from the same measures.
enum ReplyContent {
    static let insets = NSEdgeInsets(top: NoteLayout.top, left: NoteLayout.inset, bottom: 13, right: NoteLayout.inset)
    /// How far a popover's body stands off what its arrow points at, in points.
    static let arrowLength: CGFloat = 12
    /// The row's top with no question above it, so its name sits where a header would.
    static let rowTopAlone: CGFloat = 2
    /// The answer's words start this far up into the row's bottom, under the name.
    static let wordsIntoRow: CGFloat = 6
    /// The name's place in the row: inside the note's target button, which is centred in the row.
    static var nameInset: CGFloat { NoteLayout.logoSize + NoteLayout.gap }
    static var buttonTop: CGFloat { (NoteLayout.row - NoteLayout.buttonHeight) / 2 }

    static var wordsFont: NSFont { NoteLayout.font }
    static var noticeFont: NSFont { .systemFont(ofSize: 12) }
    static let measuring: NSString.DrawingOptions = [.usesLineFragmentOrigin, .usesFontLeading]

    /// Where each part goes in a body `size` big, in its own coordinates with y growing downwards.
    struct Layout: Equatable {
        var size: CGSize
        var question: CGRect?
        var rowTop: CGFloat
        var rowHeight: CGFloat
        var words: CGRect?
    }

    static func layout(_ text: String, quote: String?, notice: String?, answerer: String, foot: CGSize) -> Layout {
        let width = max(NoteLayout.width, ceil(foot.width) + insets.left + insets.right)
        let inner = width - insets.left - insets.right
        var question: CGRect?
        var rowTop = rowTopAlone
        if let quote = shown(quote) {
            let frame = NoteLayout.fieldFrame(height: NoteLayout.wordsHeight(quote))
            question = frame
            rowTop = frame.maxY + NoteLayout.belowWords
        }
        var rowHeight = NoteLayout.row
        if shown(notice) != nil {
            let line = row(answerer: answerer, notice: notice)
                .boundingRect(with: CGSize(width: inner - nameInset, height: .greatestFiniteMagnitude), options: measuring)
            rowHeight = max(rowHeight, ceil(line.height) + buttonTop * 2 + 6)
        }
        var bottom = rowTop + rowHeight
        var words: CGRect?
        if !text.isEmpty {
            let measured = wordsSize(text, wrap: inner)
            let frame = CGRect(x: insets.left, y: bottom - wordsIntoRow, width: inner, height: measured.height)
            words = frame
            bottom = frame.maxY + insets.bottom
        }
        return Layout(size: CGSize(width: width, height: ceil(bottom + foot.height)), question: question, rowTop: rowTop,
                      rowHeight: rowHeight, words: words)
    }

    /// The body's size, as `layout` lays it out.
    static func size(_ text: String, agent: String?, answerer: String? = nil, quote: String?, notice: String? = nil, foot: CGSize) -> CGSize {
        layout(text, quote: quote, notice: notice, answerer: name(agent: agent, answerer: answerer), foot: foot).size
    }

    /// Who the row says answers.
    static func name(agent: String?, answerer: String?) -> String { answerer ?? NoteBadge.label(for: agent) }

    /// The row's words: who answers, as the note's target named them, then Vignette's `notice`, which wraps.
    /// A notice is written to stand alone on the ink, so one whose subject is the answerer ("Claude
    /// couldn't answer.", "Claude's usage limit…") goes on from the name already in the row instead of
    /// repeating it. "Claude Code isn't signed in." names something else and follows a dot.
    static func row(answerer: String, notice: String?) -> NSAttributedString {
        let row = NSMutableAttributedString(string: answerer, attributes: [.font: NoteLayout.labelFont, .foregroundColor: NSColor.secondaryLabelColor])
        if let notice = shown(notice) {
            let predicate = subjectIs(answerer, of: notice) ? String(notice.dropFirst(answerer.count)) : nil
            row.append(NSAttributedString(string: predicate ?? "  ·  \(notice)", attributes: [.font: noticeFont, .foregroundColor: NSColor.secondaryLabelColor]))
        }
        return row
    }

    /// Whether `sentence` opens with `name` as its subject: the name, then "'s" or a word in lower case.
    private static func subjectIs(_ name: String, of sentence: String) -> Bool {
        guard sentence.hasPrefix(name) else { return false }
        let rest = sentence.dropFirst(name.count)
        return rest.hasPrefix("'s ") || (rest.first == " " && rest.dropFirst().first?.isLowercase == true)
    }

    static func words(_ text: String) -> NSAttributedString {
        NSAttributedString(string: text, attributes: [.font: wordsFont, .foregroundColor: NSColor.labelColor])
    }

    /// The size the words take wrapped at `wrap` points.
    static func wordsSize(_ text: String, wrap: CGFloat) -> CGSize {
        let size = words(text).boundingRect(with: CGSize(width: wrap, height: .greatestFiniteMagnitude), options: measuring).size
        return CGSize(width: ceil(size.width), height: ceil(size.height))
    }

    private static func shown(_ words: String?) -> String? {
        guard let words = words?.trimmingCharacters(in: .whitespacesAndNewlines), !words.isEmpty else { return nil }
        return words
    }
}

/// The popover's content, laid out by `ReplyContent`: the question in a field set up as the note's,
/// the row with the answerer's logo and name, and the answer's words, which cross-fade when they
/// change. The question greys once there are words under it, so the answer leads. While the agent
/// works, the thinking light runs round its rim.
@MainActor
final class ReplyView: NSView {
    private let question = NSTextField()
    private let logo = NSImageView()
    private let name = NSTextField(labelWithString: "")
    private let words = Drawn()
    let light = RimLight()

    override var isFlipped: Bool { true }

    override init(frame: CGRect) {
        super.init(frame: frame)
        NoteLayout.configure(question)
        question.isEditable = false
        question.isSelectable = false
        question.wantsLayer = true
        question.maximumNumberOfLines = NoteLayout.mostLines
        question.cell?.truncatesLastVisibleLine = true
        logo.imageScaling = .scaleProportionallyUpOrDown
        name.font = NoteLayout.labelFont
        name.textColor = .secondaryLabelColor
        name.wantsLayer = true
        question.setAccessibilityLabel("Your question")
        logo.setAccessibilityElement(false)
        logo.cell?.setAccessibilityElement(false)
        words.setAccessibilityElement(true)
        words.setAccessibilityRole(.staticText)
        words.setAccessibilityLabel("Answer")
        for view in [question, logo, name, words] as [NSView] { addSubview(view) }
        wantsLayer = true
        words.wantsLayer = true
        words.layerContentsRedrawPolicy = .onSetNeedsDisplay
        layer?.addSublayer(light)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    /// Shows `text` from `agent`, named `answerer`, under the person's `quote`, with Vignette's
    /// `notice` in the row, in a body laid out as `layout`. With `fade`, what changed cross-fades over
    /// that many seconds.
    func show(_ text: String, agent: String?, answerer: String, quote: String?, notice: String?, layout: ReplyContent.Layout,
              fade: CFTimeInterval) {
        let insets = ReplyContent.insets
        words.setAccessibilityValue(text)
        question.isHidden = layout.question == nil
        if let frame = layout.question {
            if question.stringValue != quote ?? "" { question.stringValue = quote ?? "" }
            question.frame = frame
        }
        let questionColor: NSColor = text.isEmpty ? .labelColor : .secondaryLabelColor
        if question.textColor != questionColor {
            if fade > 0 { question.layer?.add(Self.crossFade(fade), forKey: "colour") }
            question.textColor = questionColor
        }
        let button = layout.rowTop + ReplyContent.buttonTop
        logo.image = agent.flatMap { Agent.logo(for: $0) }
        logo.frame = CGRect(x: insets.left, y: button + (NoteLayout.buttonHeight - NoteLayout.logoSize) / 2, width: NoteLayout.logoSize, height: NoteLayout.logoSize)
        let x = insets.left + ReplyContent.nameInset
        let row = ReplyContent.row(answerer: answerer, notice: notice)
        if name.attributedStringValue != row {
            if fade > 0, !name.stringValue.isEmpty { name.layer?.add(Self.crossFade(fade), forKey: "row") }
            name.attributedStringValue = row
        }
        if notice == nil || notice?.isEmpty == true {
            // As the note's target names it, so the one hands over to the other unseen.
            name.maximumNumberOfLines = 1
            name.lineBreakMode = .byTruncatingMiddle
            let line = ceil(name.intrinsicContentSize.height)
            name.frame = CGRect(x: x, y: button + (NoteLayout.buttonHeight - line) / 2, width: NoteLayout.labelWidth(answerer), height: line)
        } else {
            name.maximumNumberOfLines = 0
            name.lineBreakMode = .byWordWrapping
            let width = layout.size.width - insets.right - x
            let height = ceil(row.boundingRect(with: CGSize(width: width - 4, height: .greatestFiniteMagnitude), options: ReplyContent.measuring).height)
            name.frame = CGRect(x: x, y: button + 3, width: width, height: height)
        }
        let changed = words.text?.string != text
        if changed, fade > 0, words.text != nil, !(words.text?.string.isEmpty ?? true) {
            words.layer?.add(Self.crossFade(fade), forKey: "words")
        }
        words.isHidden = layout.words == nil
        words.frame = layout.words ?? .zero
        words.text = ReplyContent.words(text)
    }

    private static func crossFade(_ duration: CFTimeInterval) -> CATransition {
        let fade = CATransition()
        fade.type = .fade
        fade.duration = duration
        return fade
    }

    /// Draws an attributed string in its bounds, as `ReplyContent` measured it.
    private final class Drawn: NSView {
        var text: NSAttributedString? { didSet { needsDisplay = true } }
        override var isFlipped: Bool { true }
        /// Blended with the glass as the question's label is, or over a dark window the answer drew
        /// lighter than the greyed question above it.
        override var allowsVibrancy: Bool { true }
        override func draw(_ dirtyRect: NSRect) { text?.draw(with: bounds, options: ReplyContent.measuring) }
    }
}
