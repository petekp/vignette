import CoreGraphics
import Foundation

/// The small Mac's wallpaper: a small four-point star and a dot tiled as a desktop pattern, one bit a cell in two
/// colours at the page's cell size, the same in light and dark mode. Its ground is dark, so macOS writes the menu bar
/// in white over it.
enum InkDemoWallpaper {
    /// Cells across and down the desktop: the page's cell size, which is 1.5 of the screen's points.
    private static let cells = (width: 251, height: 162)
    private static let ground = CGColor(srgbRed: 0.15, green: 0.26, blue: 0.3, alpha: 1)
    private static let ink = CGColor(srgbRed: 0.27, green: 0.42, blue: 0.45, alpha: 1)
    private static let tile = [
        "........",
        "...#....",
        "..###...",
        "...#....",
        "........",
        "........",
        ".......#",
        "........",
    ].map(Array.init)

    /// Whether the cell at `x`, `y` takes the ink. Each row of tiles is offset by half a tile from the one above.
    private static func inks(_ x: Int, _ y: Int) -> Bool {
        tile[y % 8][(x + (y / 8 % 2) * 4) % 8] == "#"
    }

    /// The wallpaper's cells as an image, a pixel a cell, for nearest-neighbour scaling.
    @MainActor static let image: CGImage? = {
        let (width, height) = cells
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                      space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.setFillColor(ground)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.setFillColor(ink)
        for y in 0..<height {
            for x in 0..<width where inks(x, y) {
                context.fill(CGRect(x: x, y: height - 1 - y, width: 1, height: 1))
            }
        }
        return context.makeImage()
    }()
}

/// The demo's corners: today's, or the new rule, while the two are compared.
enum InkDemoCorners: Sendable {
    case today
    /// The card keeps Vignette's own corner at half size. The screen is concentric with it in its corner, so its
    /// radius is the card's plus the card's margin. The browser window has a macOS 26 toolbar window's 26 points,
    /// at the desktop's scale, where a point is a real Mac's point. Every corner is continuous.
    case new

    @MainActor static var shown: InkDemoCorners = .new

    /// The screen's corner radius, in the screen's points.
    @MainActor static var screen: CGFloat {
        guard shown == .new else { return 12 }
        let ui = Settings.shared.data.ui
        return (ui.cardCornerRadius + ui.screenMargin) * InkDemoPlayer.pinScale
    }

    /// The browser window's corner radius, in desktop points.
    @MainActor static var window: CGFloat { shown == .new ? 26 : 20 }
}
