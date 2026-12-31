import AppKit

/// The small marker the Comment cursor carries, up and to the right of its cross. A comment's own marker grows out of it (`PinLift`).
enum PinPointerMarker {
    static let side: CGFloat = 10
    /// From the cursor's hot spot to the marker's tip.
    static let toTip = CGVector(dx: 4, dy: -4)

    /// How many times its size macOS shows the pointer, as set under Accessibility.
    static var pointerScale: CGFloat {
        let size = CFPreferencesCopyAppValue("mouseDriverCursorSize" as CFString, "com.apple.universalaccess" as CFString) as? Double
        return CGFloat(size.map { min(max($0, 1), 4) } ?? 1)
    }

    /// The picture's side, with the tip in its middle.
    private static let picture: CGFloat = 24

    /// It as the cursor shows it, its tip where the layer's position is.
    static func layer(color: SRGB, scale: CGFloat) -> CALayer {
        let layer = CALayer(), pixels = Int((picture * scale).rounded())
        layer.bounds = CGRect(x: 0, y: 0, width: picture, height: picture)
        layer.contentsScale = scale
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return layer }
        ctx.concatenate(CGAffineTransform(a: scale, b: 0, c: 0, d: -scale, tx: 0, ty: CGFloat(pixels)))
        draw(in: ctx, tip: CGPoint(x: picture / 2, y: picture / 2), color: color)
        layer.contents = ctx.makeImage()
        return layer
    }

    /// Draws it with its tip at `tip`, in a context whose y runs down.
    static func draw(in ctx: CGContext, tip: CGPoint, color: SRGB) {
        let body = PinTeardrop(number: 0, agent: false, tip: tip, orientation: .upRight, side: side, style: MarkStyle.standard.pin).body
        ctx.setLineJoin(.round)
        for (width, gray, alpha) in [(CGFloat(3.5), CGFloat(0), CGFloat(0.3)), (2, 1, 1)] {
            ctx.addPath(body)
            ctx.setLineWidth(width)
            ctx.setStrokeColor(gray: gray, alpha: alpha)
            ctx.strokePath()
        }
        ctx.addPath(body)
        ctx.setFillColor(color.cgColor)
        ctx.fillPath()
    }
}

/// How much of its marker the pointer carries. One goes to a comment, and the next grows out of its tip once that one is let go
/// and has grown, or has faded.
struct PointerMarkerGrowth {
    private(set) var share: CGFloat
    private var velocity: CGFloat = 0
    private var last: CFTimeInterval?
    private var fadedAt: CFTimeInterval = 0

    init(share: CGFloat = 1) { self.share = share }

    /// The comment's marker is fading, and is gone at `time`.
    mutating func wait(until time: CFTimeInterval) { fadedAt = time }

    mutating func step(isAway: Bool, at time: CFTimeInterval, settling: Double) {
        defer { last = time }
        guard !isAway, time >= fadedAt else {
            (share, velocity) = (0, 0)
            return
        }
        guard share < 1, settling > 0 else {
            (share, velocity) = (1, 0)
            return
        }
        (share, velocity) = Tween.spring(value: share, velocity: velocity, target: 1, settling: settling,
                                         dt: min(max(time - (last ?? time), 0), PinLift.longestStep))
        if Tween.settled(value: share, velocity: velocity, target: 1) { (share, velocity) = (1, 0) }
    }
}
