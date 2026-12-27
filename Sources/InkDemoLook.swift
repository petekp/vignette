import CoreGraphics
import Foundation
import SwiftUI

/// The four wallpapers the demo's small Mac can show, while one is picked. Each is drawn as the page is,
/// one bit a cell in two colours, at the page's cell size, once.
enum InkDemoWallpaper: Int, CaseIterable, Sendable {
    /// A star chart's grid: dotted circles of declination and lines of right ascension round a pole above the screen.
    case chartGrid = 1
    /// An ordered dither from night at the top to a pale sky at the bottom, a little paler to the right, as MacPaint shaded.
    case ditheredDusk
    /// A planisphere's engraved rim, with its tick marks, on atlas paper: a ring round the window, which shows at its sides.
    case planisphere
    /// A small four-point star tiled as a desktop pattern.
    case starPattern

    @MainActor static var shown: InkDemoWallpaper = .chartGrid

    /// Cells across and down the desktop: the page's cell size, which is 1.5 of the screen's points.
    static let cells = (width: 251, height: 162)

    /// It has a light version and a dark one.
    var followsAppearance: Bool { self == .chartGrid || self == .ditheredDusk }

    /// Light enough that macOS writes the menu bar in black over it.
    func isLight(dark: Bool) -> Bool {
        guard let parts = colours(dark: dark).ground.components, parts.count >= 3 else { return false }
        return 0.2126 * parts[0] + 0.7152 * parts[1] + 0.0722 * parts[2] > 0.6
    }

    /// The wallpaper's two colours: its ground and its ink.
    func colours(dark: Bool) -> (ground: CGColor, ink: CGColor) {
        let dark = dark && followsAppearance
        func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> CGColor { CGColor(srgbRed: r, green: g, blue: b, alpha: 1) }
        switch self {
        case .chartGrid: return dark ? (rgb(0.06, 0.11, 0.24), rgb(0.2, 0.31, 0.52)) : (rgb(0.84, 0.88, 0.93), rgb(0.6, 0.68, 0.82))
        case .ditheredDusk: return dark ? (rgb(0.05, 0.07, 0.14), rgb(0.3, 0.37, 0.5)) : (rgb(0.6, 0.66, 0.76), rgb(0.9, 0.92, 0.95))
        case .planisphere: return (rgb(0.88, 0.83, 0.73), rgb(0.6, 0.5, 0.39))
        case .starPattern: return (rgb(0.15, 0.26, 0.3), rgb(0.27, 0.42, 0.45))
        }
    }

    /// The cells under the menu bar's words, with a cell round them: the app's menus on the left and the clock on the right.
    private static let menuWords = (rows: 1...6, columns: [3...76, 211...248])

    /// Whether the cell at `x`, `y` takes the ink. A wallpaper's lines keep clear of the menu bar's words.
    func inks(_ x: Int, _ y: Int) -> Bool {
        let fx = Double(x), fy = Double(y)
        let underWords = Self.menuWords.rows.contains(y) && Self.menuWords.columns.contains { $0.contains(x) }
        switch self {
        case .chartGrid:
            guard !underWords else { return false }
            let pole = (x: -30.0, y: -70.0), dx = fx - pole.x, dy = fy - pole.y, r = hypot(dx, dy)
            let onCircle = abs(r.truncatingRemainder(dividingBy: 18) - 9) > 8.5
            let angle = atan2(dy, dx) * 180 / .pi, step = 9.0
            let onMeridian = abs((angle + step / 2).truncatingRemainder(dividingBy: step) - step / 2) * .pi / 180 * r < 0.5 && r > 60
            return (onCircle || onMeridian) && (x + y) % 2 == 0
        case .ditheredDusk:
            let level = (fx / Double(Self.cells.width) * 0.15 + fy / Double(Self.cells.height) * 0.85)
            return Double(Self.bayer[y % 8][x % 8]) / 64 < level * level * 1.1
        case .planisphere:
            guard !underWords else { return false }
            // Centred on the window, so its rim runs down the strips of desktop on either side of it.
            let centre = (x: 125.0, y: 81.0), r = hypot(fx - centre.x, fy - centre.y), inner = 120.0, outer = 124.5
            if abs(r - inner) < 0.55 || abs(r - outer) < 0.55 { return true }
            let angle = atan2(fy - centre.y, fx - centre.x) * 180 / .pi + 180
            let near2 = abs((angle + 1).truncatingRemainder(dividingBy: 2) - 1) * .pi / 180 * r < 0.5
            let near10 = abs((angle + 5).truncatingRemainder(dividingBy: 10) - 5) * .pi / 180 * r < 0.6
            return (near2 && r > inner && r < inner + 2.5) || (near10 && r > inner && r < outer)
        case .starPattern:
            let tile = [
                "........",
                "...#....",
                "..###...",
                "...#....",
                "........",
                "........",
                ".......#",
                "........",
            ]
            let row = Array(tile[y % 8]), column = (x + (y / 8 % 2) * 4) % 8
            return row[column] == "#"
        }
    }

    private static let bayer: [[Int]] = [
        [0, 32, 8, 40, 2, 34, 10, 42], [48, 16, 56, 24, 50, 18, 58, 26], [12, 44, 4, 36, 14, 46, 6, 38], [60, 28, 52, 20, 62, 30, 54, 22],
        [3, 35, 11, 43, 1, 33, 9, 41], [51, 19, 59, 27, 49, 17, 57, 25], [15, 47, 7, 39, 13, 45, 5, 37], [63, 31, 55, 23, 61, 29, 53, 21],
    ]

    @MainActor private static var images: [Int: CGImage] = [:]

    /// The wallpaper's cells as an image, a pixel a cell, for nearest-neighbour scaling.
    @MainActor func image(dark: Bool) -> CGImage? {
        let key = rawValue * 2 + (dark && followsAppearance ? 1 : 0)
        if let image = Self.images[key] { return image }
        let (width, height) = Self.cells
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                      space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let (ground, ink) = colours(dark: dark)
        context.setFillColor(ground)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.setFillColor(ink)
        for y in 0..<height {
            for x in 0..<width where inks(x, y) {
                context.fill(CGRect(x: x, y: height - 1 - y, width: 1, height: 1))
            }
        }
        let image = context.makeImage()
        Self.images[key] = image
        return image
    }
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
