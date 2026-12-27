import AppKit

/// The clear part of live ink's veil: a rounded rect round what the person comments on, in the coordinates of
/// whoever draws it. The dark starts `inside` within its edge and is whole `outside` past it.
struct LiveVeilOpening: Equatable {
    enum Shape: CaseIterable {
        /// Round a dragged area.
        case area
        /// Round a click, which is a circle until it takes the comment field in.
        case spot

        /// The corner radius of the edge picture, which `contentsCenter` keeps at its own size.
        var radius: CGFloat {
            switch self {
            case .area: 24
            case .spot: 120
            }
        }

        /// How far inside the opening's edge a rect must be for its corners to be fully clear.
        var clearance: CGFloat { radius - (radius - LiveVeilOpening.inside) / 2.squareRoot() + LiveVeilOpening.margin }
    }

    let shape: Shape
    private(set) var frame: CGRect

    /// With the feather, the edge of the picked mock once its circle has closed.
    static let inside: CGFloat = 14
    static let outside: CGFloat = 22.4
    /// Kept clear round the pin, its outline and the field, for their light and shadow.
    private static let margin: CGFloat = 6
    /// An area's opening is wider than the area by this share of its half, plus `areaReach`, as the mock's circle is.
    private static let areaShare: CGFloat = 0.18
    private static let areaReach: CGFloat = 10
    private static let areaMost: CGFloat = 60

    /// Round `area`, or round the `tip` of a point pin, taking in the pin's teardrop, `square`.
    init(area: CGRect?, tip: CGPoint, square: CGRect) {
        if let area {
            shape = .area
            let least = Shape.area.clearance
            let across = min(max(area.width / 2 * Self.areaShare + Self.areaReach, least), Self.areaMost)
            let down = min(max(area.height / 2 * Self.areaShare + Self.areaReach, least), Self.areaMost)
            frame = area.insetBy(dx: -across, dy: -down)
        } else {
            shape = .spot
            frame = CGRect(x: tip.x, y: tip.y, width: 0, height: 0).insetBy(dx: -Shape.spot.radius, dy: -Shape.spot.radius)
        }
        // The edge picture cannot be narrower than its two corners.
        let least = shape.radius * 2
        frame = frame.insetBy(dx: min(0, (frame.width - least) / 2), dy: min(0, (frame.height - least) / 2))
        frame = taking(in: square).frame
    }

    /// The opening grown to keep `rect` fully clear.
    func taking(in rect: CGRect) -> LiveVeilOpening {
        guard !isClear(rect) else { return self }
        var grown = self
        grown.frame = frame.union(rect.insetBy(dx: -shape.clearance, dy: -shape.clearance))
        return grown
    }

    func isClear(_ rect: CGRect) -> Bool {
        [CGPoint(x: rect.minX, y: rect.minY), CGPoint(x: rect.maxX, y: rect.minY),
         CGPoint(x: rect.minX, y: rect.maxY), CGPoint(x: rect.maxX, y: rect.maxY)].allSatisfy { darkness(at: $0) == 0 }
    }

    /// How much of the veil's strength shows at `point`, 0 to 1.
    func darkness(at point: CGPoint) -> CGFloat {
        Self.darkness(at: point, box: frame, radius: shape.radius)
    }

    static func darkness(at point: CGPoint, box: CGRect, radius: CGFloat) -> CGFloat {
        let x = abs(point.x - box.midX) - (box.width / 2 - radius), y = abs(point.y - box.midY) - (box.height / 2 - radius)
        let distance = hypot(max(x, 0), max(y, 0)) + min(max(x, y), 0) - radius
        return smoothstep((distance + inside) / (inside + outside))
    }

    static func smoothstep(_ t: CGFloat) -> CGFloat {
        let t = min(max(t, 0), 1)
        return t * t * (3 - 2 * t)
    }
}

/// The opening's soft edge, drawn once for each shape and stretched between its corners to any size.
struct LiveVeilEdge: @unchecked Sendable {
    let image: CGImage?
    /// The one point in the middle that stretches, in the image's unit coordinates.
    let center: CGRect

    /// How far the edge picture reaches past the opening's frame: past `outside`, where the dark is whole.
    static let reach: CGFloat = 23
    /// The veil's colour, from the picked mock.
    static let color = CGColor(srgbRed: 4 / 255, green: 6 / 255, blue: 14 / 255, alpha: 1)

    static let area = LiveVeilEdge(.area)
    static let spot = LiveVeilEdge(.spot)

    static func of(_ shape: LiveVeilOpening.Shape) -> LiveVeilEdge {
        switch shape {
        case .area: area
        case .spot: spot
        }
    }

    /// Draws both off the main thread, so the first press does not wait for them.
    static func makeReady() {
        DispatchQueue.global(qos: .userInitiated).async { LiveVeilOpening.Shape.allCases.forEach { _ = of($0) } }
    }

    /// One pixel a point: the edge is a slope 36 points wide, which a Retina screen's own smoothing fills in.
    private init(_ shape: LiveVeilOpening.Shape) {
        let corner = Int(shape.radius + Self.reach), side = corner * 2 + 1
        let box = CGRect(x: 0, y: 0, width: side, height: side).insetBy(dx: Self.reach, dy: Self.reach)
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        for y in 0..<side {
            for x in 0..<side {
                let dark = LiveVeilOpening.darkness(at: CGPoint(x: CGFloat(x) + 0.5, y: CGFloat(y) + 0.5), box: box, radius: shape.radius)
                let i = (y * side + x) * 4
                pixels[i] = UInt8((4 * dark).rounded())
                pixels[i + 1] = UInt8((6 * dark).rounded())
                pixels[i + 2] = UInt8((14 * dark).rounded())
                pixels[i + 3] = UInt8((255 * dark).rounded())
            }
        }
        center = CGRect(x: CGFloat(corner) / CGFloat(side), y: CGFloat(corner) / CGFloat(side), width: 1 / CGFloat(side), height: 1 / CGFloat(side))
        guard let provider = CGDataProvider(data: Data(pixels) as CFData), let space = CGColorSpace(name: CGColorSpace.sRGB) else {
            image = nil
            return
        }
        image = CGImage(width: side, height: side, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: side * 4, space: space,
                        bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                        provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }
}
