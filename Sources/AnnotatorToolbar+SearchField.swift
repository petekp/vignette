import AppKit
import SwiftUI

/// The one-line field in the session control that holds the letters typed after an `@` in the message
/// field, while they search for a session (`FieldAtSearch`). The message keeps its words as they are
/// until the search ends. The `@` itself stands in the logo's place (`ToolbarView.searchFace`).
@MainActor
final class SearchField: NSScrollView, NSTextViewDelegate {
    static let font = NSFont.systemFont(ofSize: 13, weight: .semibold)
    /// Room for the caret at each end of the letters.
    static let caretRoom: CGFloat = 2
    private static let fadeWidth: CGFloat = 12

    /// Where in the message the `@` was typed, and the image the message is for (`Model.imageNumber`).
    struct Origin {
        let place: Int
        let image: Int
    }

    /// Nil while no search is in the field.
    var origin: Origin?
    let text = SearchText(usingTextLayoutManager: false)
    /// A command of the text view's, such as an arrow's. True when it was taken.
    var onCommand: ((Selector) -> Bool)?
    var onEdit: (() -> Void)?
    private let fade = CAGradientLayer()

    override init(frame: NSRect) {
        super.init(frame: frame)
        drawsBackground = false
        horizontalScrollElasticity = .none
        verticalScrollElasticity = .none
        wantsLayer = true
        fade.startPoint = CGPoint(x: 0, y: 0.5)
        fade.endPoint = CGPoint(x: 1, y: 0.5)
        layer?.mask = fade
        documentView = text
        text.delegate = self
        text.font = Self.font
        text.textColor = .labelColor
        text.drawsBackground = false
        text.isRichText = false
        text.isAutomaticSpellingCorrectionEnabled = false
        text.isContinuousSpellCheckingEnabled = false
        text.isAutomaticTextCompletionEnabled = false
        text.isAutomaticQuoteSubstitutionEnabled = false
        text.isAutomaticDashSubstitutionEnabled = false
        text.isHorizontallyResizable = true
        text.isVerticallyResizable = false
        text.textContainer?.widthTracksTextView = false
        text.textContainer?.size = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        text.textContainer?.lineFragmentPadding = Self.caretRoom
        text.setAccessibilityRole(.textField)
        text.isSelectable = false
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    /// Empties the field for a search from an `@` typed at `origin`. `target`: the session's name on the bar.
    func open(at origin: Origin, target: String) {
        self.origin = origin
        text.string = ""
        text.isEditable = true
        text.setAccessibilityLabel("Find a session. \(target) now.")
    }

    /// Takes no keys, drops or cursor until the next search. AppKit asks the text view for these even while SwiftUI hides it.
    func close() {
        origin = nil
        text.isSelectable = false
    }

    override func layout() {
        super.layout()
        let lineHeight = text.layoutManager?.defaultLineHeight(for: Self.font) ?? bounds.height
        text.textContainerInset = NSSize(width: 0, height: max(0, (bounds.height - lineHeight) / 2))
        text.minSize = bounds.size
        text.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: bounds.height)
        text.setFrameSize(NSSize(width: max(text.frame.width, bounds.width), height: bounds.height))
        fadeScrolledLetters()
    }

    override func reflectScrolledClipView(_ clip: NSClipView) {
        super.reflectScrolledClipView(clip)
        fadeScrolledLetters()
    }

    /// Letters scrolled out at the left fade before they reach the `@`.
    private func fadeScrolledLetters() {
        guard bounds.width > 0 else { return }
        let isScrolled = contentView.bounds.minX > 0
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        fade.frame = bounds
        fade.colors = [NSColor.black.withAlphaComponent(isScrolled ? 0 : 1).cgColor, NSColor.black.cgColor]
        fade.locations = [0, NSNumber(value: Self.fadeWidth / bounds.width)]
        CATransaction.commit()
    }

    func textDidChange(_ notification: Notification) { onEdit?() }

    func textView(_ textView: NSTextView, doCommandBy command: Selector) -> Bool { onCommand?(command) ?? false }
}

final class SearchText: NSTextView {
    var onResign: (() -> Void)?

    override func resignFirstResponder() -> Bool {
        let resigns = super.resignFirstResponder()
        if resigns { onResign?() }
        return resigns
    }
}

struct SearchFieldSpot: NSViewRepresentable {
    let field: SearchField
    func makeNSView(context: Context) -> SearchField { field }
    func updateNSView(_ nsView: SearchField, context: Context) {}
}

extension NSTextView {
    /// The caret's line on the screen, with no width.
    var caretOnScreen: NSRect {
        firstRect(forCharacterRange: NSRange(location: selectedRange().location, length: 0), actualRange: nil)
    }
}
