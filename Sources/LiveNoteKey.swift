import AppKit

/// What Return does now, at the end of the note's row: the Return sign, with words in front of it when Return does more than ask.
@MainActor
final class NoteKey: NSView {
    private let words = NSTextField(labelWithString: "")
    private let sign = NSImageView()
    private static let gap: CGFloat = 1

    init() {
        super.init(frame: .zero)
        // At this weight its lines are as thick as the sign's.
        words.font = .systemFont(ofSize: NoteLayout.labelFont.pointSize)
        words.textColor = NoteLayout.quietColor
        sign.image = NoteLayout.icon("return")
        sign.contentTintColor = NoteLayout.quietColor
        sign.imageScaling = .scaleNone
        for view in [words, sign] {
            view.setAccessibilityElement(false)
            addSubview(view)
        }
        wantsLayer = true
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    /// Takes the size of what it shows, as high as the row's buttons.
    func show(_ button: LivePins.Button) {
        let (text, tip) = switch button {
        case .plain: ("", "Return asks")
        case .next: ("Next", "Return goes to the next pin")
        case .send(let count): ("Send \(count)", "Return sends every pin")
        }
        words.stringValue = text
        toolTip = tip
        words.sizeToFit()
        let height = NoteLayout.buttonHeight, signWidth = NoteLayout.iconWidth(sign.image)
        let wordsWidth = text.isEmpty ? 0 : words.frame.width + Self.gap
        words.setFrameOrigin(CGPoint(x: 0, y: (height - words.frame.height) / 2))
        sign.frame = CGRect(x: wordsWidth, y: 0, width: signWidth, height: height)
        setFrameSize(CGSize(width: wordsWidth + signWidth, height: height))
    }
}
