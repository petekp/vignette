import AppKit
import SwiftUI

/// What a card's sheet shows: the card as the stack draws it, with its marks, its resting border and
/// its badge. The hover dim, the ring and the buttons are not on it, since they fade where they are.
/// Only what is already decoded is drawn.
struct PeelPicture: @unchecked Sendable {
    /// The picture's pixels, from the top left.
    struct Bitmap: @unchecked Sendable {
        fileprivate let context: CGContext
        let data: UnsafeRawPointer
        var width: Int { context.width }
        var height: Int { context.height }
        var bytesPerRow: Int { context.bytesPerRow }
    }

    /// The colours the sheets' surfaces show.
    static let space = CGColorSpace(name: CGColorSpace.displayP3)

    let size: CGSize
    private let scale: CGFloat
    private let ui: UITweaks
    private let image: CGImage?
    private let imageSize: CGSize
    private let drawing: Drawing?
    private let badge: CGImage?
    private let matte: CGColor

    /// What the card's picture is made of, read on the main thread, for `draw` to draw on any other.
    /// `card` is drawn `size` points large, at `scale` pixels a point.
    @MainActor
    init(_ card: Card, size: CGSize, scale: CGFloat, ui: UITweaks) {
        self.size = size
        self.scale = scale
        self.ui = ui
        image = card.image?.cgImage(forProposedRect: nil, context: nil, hints: nil)
        imageSize = card.image?.size ?? size
        drawing = card.marks?.drawing
        badge = PeelBadge.picture(of: card, size: size, scale: scale, ui: ui)
        matte = Config.matte.cgColor
    }

    func draw() -> Bitmap? {
        let width = Int((size.width * scale).rounded(.up)), height = Int((size.height * scale).rounded(.up))
        guard width > 0, height > 0, let space = Self.space,
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue),
              let data = context.data else { return nil }
        context.scaleBy(x: CGFloat(width) / size.width, y: CGFloat(height) / size.height)
        let whole = CGRect(origin: .zero, size: size)
        context.setFillColor(matte)
        context.fill(whole)
        if let image {
            let filled = filled(imageSize)
            context.interpolationQuality = .high
            context.draw(image, in: filled)
            if let drawing { draw(drawing, over: filled, in: context) }
        } else {
            context.setFillColor(gray: 0.16, alpha: 1)
            context.fill(whole)
        }
        context.addPath(ui.ring(cornerRadius: ui.cardCornerRadius).path(in: whole).cgPath)
        context.setStrokeColor(gray: 1, alpha: ui.cardBorderOpacity)
        context.setLineWidth(ui.cardBorderWidth)
        context.strokePath()
        if let badge { context.draw(badge, in: whole) }
        return Bitmap(context: context, data: UnsafeRawPointer(data))
    }

    /// Where a picture of `picture`'s shape goes when it fills a card.
    private func filled(_ picture: CGSize) -> CGRect {
        guard picture.width > 0, picture.height > 0 else { return CGRect(origin: .zero, size: size) }
        let fill = max(size.width / picture.width, size.height / picture.height)
        let drawn = CGSize(width: picture.width * fill, height: picture.height * fill)
        return CGRect(x: (size.width - drawn.width) / 2, y: (size.height - drawn.height) / 2, width: drawn.width, height: drawn.height)
    }

    private func draw(_ drawing: Drawing, over picture: CGRect, in context: CGContext) {
        guard drawing.pixels.width > 0, drawing.pixels.height > 0 else { return }
        context.saveGState()
        // A drawing's units are the image's px from its top left, y down.
        context.translateBy(x: picture.minX, y: size.height - picture.minY)
        context.scaleBy(x: picture.width / CGFloat(drawing.pixels.width), y: -picture.height / CGFloat(drawing.pixels.height))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
        drawing.draw(in: context, style: ui.textStyle, markStyle: ui.markStyle)
        NSGraphicsContext.restoreGraphicsState()
        context.restoreGState()
    }
}

/// A card's badge as a picture. SwiftUI takes one to four milliseconds over each, on the main thread, so
/// the stack makes them while it stands still (`ThumbnailController.prepareBadge`) and keeps them.
@MainActor
enum PeelBadge {
    private struct Key: Hashable {
        let words: String
        let size: CGSize
        let scale: CGFloat
        let circle: CGFloat
    }
    private static var kept: [Key: CGImage] = [:]
    private static let most = 40

    private static func key(of card: Card, _ tab: CardTab?, size: CGSize, scale: CGFloat, ui: UITweaks) -> Key? {
        guard tab != nil || card.shot.kind == .recording else { return nil }
        let words = tab.map { "\($0)" } ?? "recording \(card.duration ?? 0)"
        return Key(words: words, size: size, scale: scale, circle: ui.selectionCircleSize)
    }

    /// The card has a badge with no picture yet.
    static func isMissing(_ card: Card, size: CGSize, scale: CGFloat, ui: UITweaks) -> Bool {
        key(of: card, CardTab(card), size: size, scale: scale, ui: ui).map { kept[$0] == nil } ?? false
    }

    static func picture(of card: Card, size: CGSize, scale: CGFloat, ui: UITweaks) -> CGImage? {
        let tab = CardTab(card)
        guard let key = key(of: card, tab, size: size, scale: scale, ui: ui) else { return nil }
        if let picture = kept[key] { return picture }
        let picture = tab.map { tab in
            render(AgentBadge(agent: tab.agent, label: tab.label, shorterLabel: tab.shorterLabel, glyph: tab.glyph,
                              size: ui.selectionCircleSize, cardWidth: size.width, foldDuration: 0, queued: tab.queued,
                              onUnsend: {}, onOverControl: { _ in }).padding(AgentBadgeFit.inset), size: size, scale: scale)
        } ?? render(RecordingBadge(duration: card.duration, size: ui.selectionCircleSize).padding(CardView.buttonPad), size: size, scale: scale)
        if kept.count >= most { kept = [:] }
        kept[key] = picture
        return picture
    }

    private static func render(_ badge: some View, size: CGSize, scale: CGFloat) -> CGImage? {
        let renderer = ImageRenderer(content: badge.frame(width: size.width, height: size.height, alignment: .topTrailing).clipped())
        renderer.scale = scale
        return renderer.cgImage
    }
}
