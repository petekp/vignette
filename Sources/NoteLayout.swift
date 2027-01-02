import AppKit

/// What the note and the conversation that takes its place share, so the one hands over to the
/// other without a seam: the width, the words' font and place, and the row under them.
enum NoteLayout {
    static let width: CGFloat = 300
    static let inset: CGFloat = 12
    static let top: CGFloat = 11
    static let belowWords: CGFloat = 4
    static let row: CGFloat = 34
    static let mostLines = 5
    /// Where an `NSTextField` without a border starts its words, past its frame's left edge: its text
    /// container's line fragment padding.
    static let fieldTextInset: CGFloat = 2
    static var font: NSFont { .systemFont(ofSize: NSFont.systemFontSize) }
    /// Full white or black, as a system popover blends its words. `labelColor` is 85 % of that.
    static let wordsColor = NSColor.ink(dark: 1, light: 1)
    /// The quieter words on the same glass: the ↩, the target's name once the note is sent, and the reply's row and question.
    static let quietColor = NSColor.ink(dark: quiet.dark, light: quiet.light)
    private static let quiet: (dark: CGFloat, light: CGFloat) = (0.65, 0.67)

    /// The strength of `quietColor` in `appearance`, for what fades between it and `wordsColor`.
    static func quietStrength(in appearance: NSAppearance) -> CGFloat {
        appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? quiet.dark : quiet.light
    }
    static var lineHeight: CGFloat { ceil(font.ascender - font.descender + font.leading) }
    static var wordsWidth: CGFloat { width - inset * 2 }
    static var fieldWidth: CGFloat { wordsWidth + fieldTextInset * 2 }

    static func size(lines: Int) -> CGSize {
        CGSize(width: width, height: top + CGFloat(lines) * lineHeight + belowWords + row)
    }

    /// The height of `text`'s lines wrapped as the field wraps them, from one line to `mostLines`.
    static func wordsHeight(_ text: String) -> CGFloat {
        let measured = NSAttributedString(string: text, attributes: [.font: font])
            .boundingRect(with: CGSize(width: wordsWidth, height: .greatestFiniteMagnitude), options: [.usesLineFragmentOrigin, .usesFontLeading])
        return min(max(ceil(measured.height), lineHeight), lineHeight * CGFloat(mostLines))
    }

    /// The field's frame for words `height` high, in a flipped view.
    static func fieldFrame(height: CGFloat) -> CGRect {
        CGRect(x: inset - fieldTextInset, y: top, width: fieldWidth, height: height)
    }

    /// Sets `field` up to show the person's words as the note does.
    @MainActor
    static func configure(_ field: NSTextField) {
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.font = font
        field.textColor = wordsColor
        field.cell?.wraps = true
        field.cell?.isScrollable = false
        field.cell?.usesSingleLineMode = false
        field.lineBreakMode = .byWordWrapping
    }

    /// The row's target: its logo, `logoSize` square, `inset` from the left, then its name, `gap`
    /// after it, in `labelFont`.
    static let logoSize: CGFloat = 14
    static let gap: CGFloat = 5
    static var labelFont: NSFont { .systemFont(ofSize: 12, weight: .medium) }
    /// A symbol of the row. The ↩ has the size and weight of `labelFont`.
    static func icon(_ symbol: String, size: CGFloat = labelFont.pointSize, weight: NSFont.Weight = .medium, describedAs words: String? = nil) -> NSImage? {
        NSImage(systemSymbolName: symbol, accessibilityDescription: words)?.withSymbolConfiguration(.init(pointSize: size, weight: weight))
    }
    /// How far a symbol's ink stays inside its image on each side.
    static let iconBearing: CGFloat = 1
    /// From the ↩ to the trash, more than from the words before the ↩ to it: what Return does is one thing, and the trash another.
    static let trashGap: CGFloat = 12
    static func iconWidth(_ icon: NSImage?) -> CGFloat { icon?.size.width ?? 0 }
    /// The target button's height, centred in the row.
    static let buttonHeight: CGFloat = 22
    /// The widest a name is shown in the note's row, which the ↩ and the trash share, and in the answer's. Past it the name is cut
    /// in the middle.
    static let longestTarget: CGFloat = 140
    static let longestAnswerer: CGFloat = 180

    /// The width a label of `title` takes in the row, cut at `longest`. A label's cell draws its
    /// words a couple of points in from each side.
    static func labelWidth(_ title: String, upTo longest: CGFloat) -> CGFloat {
        min(ceil((title as NSString).size(withAttributes: [.font: labelFont]).width) + 4, longest)
    }
}

extension NSColor {
    /// White over a dark appearance and black over a light one, each at its strength.
    static func ink(dark: CGFloat, light: CGFloat) -> NSColor {
        NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            return isDark ? NSColor(white: 1, alpha: dark) : NSColor(white: 0, alpha: light)
        }
    }
}
