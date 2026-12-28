import Foundation

/// The demo page's pixel tools: an 8 × 8 ordered dither, a fixed hash, and lines a pixel at a time.
enum InkDemoGlyphs {
    private static let bayer: [Double] = [0, 32, 8, 40, 2, 34, 10, 42, 48, 16, 56, 24, 50, 18, 58, 26, 12, 44, 4, 36, 14, 46, 6, 38, 60, 28, 52, 20,
                                          62, 30, 54, 22, 3, 35, 11, 43, 1, 33, 9, 41, 51, 19, 59, 27, 49, 17, 57, 25, 15, 47, 7, 39, 13, 45, 5, 37,
                                          63, 31, 55, 23, 61, 29, 53, 21].map { ($0 + 0.5) / 64 }

    /// The dither's threshold at a cell, between 0 and 1.
    static func dither(_ i: Int, _ j: Int) -> Double { bayer[(j & 7) * 8 + (i & 7)] }

    /// A fixed pseudo-random number in 0..<1 for `i`, the same on every run.
    static func hash(_ i: Double) -> Double {
        let s = sin(i * 127.1 + 311.7) * 43758.5453
        return s - s.rounded(.down)
    }

    static func line(_ x0: Double, _ y0: Double, _ x1: Double, _ y1: Double, _ plot: (Int, Int) -> Void) {
        var x = Int(x0.rounded()), y = Int(y0.rounded())
        let ex = Int(x1.rounded()), ey = Int(y1.rounded())
        let dx = abs(ex - x), dy = -abs(ey - y), sx = x < ex ? 1 : -1, sy = y < ey ? 1 : -1
        var e = dx + dy
        while true {
            plot(x, y)
            if x == ex && y == ey { break }
            let e2 = 2 * e
            if e2 >= dy { e += dy; x += sx }
            if e2 <= dx { e += dx; y += sy }
        }
    }
}
