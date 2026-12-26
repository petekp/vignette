import AppKit

/// The part of a tag on one line: its letters, and the glow that goes behind the comment's words. Each is
/// one gradient seen through a picture of the letters, so a frame changes only the gradient's colours.
@MainActor
struct TagLayers {
    let letters = CAGradientLayer()
    let glow = CAGradientLayer()
    /// Where the gradient's stops are in the whole tag, 0 to 1. A tag on two lines goes on from one to the next.
    private let places: [Double]

    /// How far the glow blurs, and how far past the letters its layer reaches to hold it.
    private static let blur: CGFloat = 5, reach: CGFloat = 16
    /// Room for a letter that leans out of its own box.
    private static let overhang: CGFloat = 2
    /// How far, in words, the glow trails the letters.
    private static let trail = 0.1
    private static let stopsInAWord = 24.0

    /// The layers of each tag in `words`, as `cell` lays them out in `size`.
    static func make(for words: CommentWords.Posted, in cell: NSTextFieldCell, size: CGSize, scale: CGFloat) -> [TagLayers] {
        let storage = NSTextStorage(attributedString: words.text), layout = NSLayoutManager()
        let container = NSTextContainer(size: CGSize(width: size.width, height: .greatestFiniteMagnitude))
        // NSTextFieldCell insets its words by this much on each side.
        container.lineFragmentPadding = 2
        layout.addTextContainer(container)
        storage.addLayoutManager(layout)
        return words.tags.flatMap { tag in
            var lines: [(range: NSRange, box: CGRect)] = []
            let glyphs = layout.glyphRange(forCharacterRange: tag, actualCharacterRange: nil)
            layout.enumerateLineFragments(forGlyphRange: glyphs) { _, _, _, line, _ in
                let range = layout.characterRange(forGlyphRange: NSIntersectionRange(line, glyphs), actualGlyphRange: nil)
                let trimmed = (storage.string as NSString).trimmingSpace(at: range)
                guard trimmed.length > 0 else { return }
                let box = layout.boundingRect(forGlyphRange: layout.glyphRange(forCharacterRange: trimmed, actualCharacterRange: nil), in: container)
                lines.append((trimmed, box))
            }
            let width = lines.reduce(0) { $0 + $1.box.width }
            var before: CGFloat = 0
            return lines.map { line in
                defer { before += line.box.width }
                let span = Double(before / width)...Double((before + line.box.width) / width)
                return TagLayers(range: line.range, box: line.box, span: span, words: words.text, cell: cell, size: size, scale: scale)
            }
        }
    }

    private init(range: NSRange, box: CGRect, span: ClosedRange<Double>, words: NSAttributedString, cell: NSTextFieldCell,
                 size: CGSize, scale: CGFloat) {
        let length = span.upperBound - span.lowerBound, steps = max(1, Int((length * Self.stopsInAWord).rounded(.up)))
        places = (0...steps).map { span.lowerBound + length * Double($0) / Double(steps) }
        let alone = NSMutableAttributedString(attributedString: words)
        alone.addAttribute(.foregroundColor, value: NSColor.clear, range: NSRange(location: 0, length: alone.length))
        alone.addAttribute(.foregroundColor, value: NSColor.black, range: range)
        cell.attributedStringValue = alone
        for (layer, reach, blur) in [(letters, Self.overhang, CGFloat(0)), (glow, Self.reach, Self.blur)] {
            let frame = box.insetBy(dx: -reach, dy: -reach).integral
            layer.frame = frame
            layer.startPoint = CGPoint(x: (box.minX - frame.minX) / frame.width, y: 0.5)
            layer.endPoint = CGPoint(x: (box.maxX - frame.minX) / frame.width, y: 0.5)
            layer.locations = (0...steps).map { NSNumber(value: Double($0) / Double(steps)) }
            let mask = CALayer()
            mask.frame = CGRect(origin: .zero, size: frame.size)
            mask.contentsScale = scale
            let drawn = Self.picture(of: cell, size: size, in: frame, scale: scale)
            mask.contents = blur > 0 ? drawn.flatMap { Self.blurred($0, by: blur * scale) } : drawn
            layer.mask = mask
        }
    }

    func show(_ light: TagLight, colors: TagColors, strength: Double, glow glowStrength: Double) {
        letters.colors = places.map { colors.letters(at: light.level(at: $0) * strength) }
        glow.colors = places.map { colors.glow(at: light.level(at: $0, behind: Self.trail) * strength, strength: glowStrength) }
    }

    /// What `cell` draws in `frame`.
    private static func picture(of cell: NSTextFieldCell, size: CGSize, in frame: CGRect, scale: CGFloat) -> CGImage? {
        let width = Int((frame.width * scale).rounded(.up)), height = Int((frame.height * scale).rounded(.up))
        guard let context = context(width: width, height: height) else { return nil }
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: scale, y: -scale)
        context.translateBy(x: -frame.minX, y: -frame.minY)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
        cell.drawInterior(withFrame: CGRect(origin: .zero, size: size), in: NSView())
        NSGraphicsContext.restoreGraphicsState()
        return context.makeImage()
    }

    /// Only the blur of `picture`, `blur` pixels wide. It is the shadow of a finished picture, since a cell whose
    /// line nearly fills it clips what it draws to its own frame, and a shadow with it.
    private static func blurred(_ picture: CGImage, by blur: CGFloat) -> CGImage? {
        guard let context = context(width: picture.width, height: picture.height) else { return nil }
        // The picture is drawn beside the context, and only its shadow falls in it. A shadow's blur is twice the
        // Gaussian's deviation.
        context.setShadow(offset: CGSize(width: picture.width, height: 0), blur: 2 * blur, color: .black)
        context.draw(picture, in: CGRect(x: -picture.width, y: 0, width: picture.width, height: picture.height))
        return context.makeImage()
    }

    private static func context(width: Int, height: Int) -> CGContext? {
        CGColorSpace(name: CGColorSpace.sRGB).flatMap {
            CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: $0,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        }
    }
}

private extension NSString {
    /// `range` without the spaces that end it, which a line leaves at its end where it wraps.
    func trimmingSpace(at range: NSRange) -> NSRange {
        var trimmed = range
        while trimmed.length > 0, let last = UnicodeScalar(character(at: NSMaxRange(trimmed) - 1)), CharacterSet.whitespacesAndNewlines.contains(last) {
            trimmed.length -= 1
        }
        return trimmed
    }
}
