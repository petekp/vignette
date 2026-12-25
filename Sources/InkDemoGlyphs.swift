import Foundation

/// The demo sky's pixel tools: an 8 × 8 ordered dither, lines and circles a pixel at a time, and two
/// bitmap fonts, five by seven and three by five, for the captions the sky types.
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

    static func circle(_ cx: Int, _ cy: Int, _ r: Int, _ plot: (Int, Int) -> Void) {
        var x = r, y = 0, e = 1 - r
        while x >= y {
            for (a, b) in [(x, y), (y, x), (-y, x), (-x, y), (-x, -y), (-y, -x), (y, -x), (x, -y)] { plot(cx + a, cy + b) }
            y += 1
            if e < 0 { e += 2 * y + 1 } else { x -= 1; e += 2 * (y - x) + 1 }
        }
    }

    // MARK: Fonts

    typealias Glyph = [String]

    private static let large: [Character: Glyph] = [
        "A": [".###.", "#...#", "#...#", "#####", "#...#", "#...#", "#...#"], "I": ["###", ".#.", ".#.", ".#.", ".#.", ".#.", "###"],
        "M": ["#...#", "##.##", "#.#.#", "#.#.#", "#...#", "#...#", "#...#"], "R": ["####.", "#...#", "#...#", "####.", "#.#..", "#..#.", "#...#"],
        "4": ["...#.", "..##.", ".#.#.", "#..#.", "#####", "...#.", "...#."], "7": ["#####", "....#", "...#.", "..#..", ".#...", ".#...", ".#..."],
        " ": ["...", "...", "...", "...", "...", "...", "..."],
    ]
    /// The bold M drawn whole: thickening the thin one fills its middle row and makes it read as an H.
    private static let boldM: Glyph = ["##...##", "###.###", "##.#.##", "##.#.##", "##...##", "##...##", "##...##"]
    private static let small: [Character: Glyph] = [
        "A": [".#.", "#.#", "###", "#.#", "#.#"], "E": ["###", "#..", "##.", "#..", "###"], "G": [".##", "#..", "#.#", "#.#", ".##"],
        "H": ["#.#", "#.#", "###", "#.#", "#.#"], "I": ["###", ".#.", ".#.", ".#.", "###"], "L": ["#..", "#..", "#..", "#..", "###"],
        "M": ["#...#", "##.##", "#.#.#", "#...#", "#...#"], "N": ["#..#", "##.#", "#.##", "#..#", "#..#"], "O": [".#.", "#.#", "#.#", "#.#", ".#."],
        "P": ["##.", "#.#", "##.", "#..", "#.."], "R": ["##.", "#.#", "##.", "#.#", "#.#"], "S": [".##", "#..", ".#.", "..#", "##."],
        "T": ["###", ".#.", ".#.", ".#.", ".#."], "U": ["#.#", "#.#", "#.#", "#.#", "###"], "X": ["#.#", "#.#", ".#.", "#.#", "#.#"],
        "Y": ["#.#", "#.#", ".#.", ".#.", ".#."], "2": ["##.", "..#", ".#.", "#..", "###"], "3": ["##.", "..#", ".#.", "..#", "##."],
        "-": ["..", "..", "##", "..", ".."], " ": ["..", "..", "..", "..", ".."],
    ]

    private static func glyph(_ font: [Character: Glyph], _ character: Character) -> Glyph { font[character] ?? font[" "] ?? [] }

    /// Plots `glyph` with its top left at `x`, `y`.
    private static func plot(_ glyph: Glyph, _ x: Int, _ y: Int, _ plot: (Int, Int) -> Void) {
        for (j, row) in glyph.enumerated() {
            for (i, cell) in row.enumerated() where cell == "#" { plot(x + i, y + j) }
        }
    }

    /// The small font's width for `text`, a cell between characters.
    static func smallWidth(_ text: String) -> Int {
        text.reduce(-1) { $0 + (glyph(small, $1).first?.count ?? 0) + 1 }
    }

    static func smallText(_ text: String, _ x: Int, _ y: Int, count: Int, _ plot: (Int, Int) -> Void) {
        var cx = x
        for character in text.prefix(count) {
            let g = glyph(small, character)
            Self.plot(g, cx, y, plot)
            cx += (g.first?.count ?? 0) + 1
        }
    }

    /// A caption's first line in bold capitals, each stroke two cells wide, as the 1984 system font
    /// drew them.
    private static func bold(_ character: Character) -> (glyph: Glyph, thicken: Bool) {
        character == "M" ? (boldM, false) : (glyph(large, character), true)
    }

    static func boldWidth(_ text: String) -> Int {
        text.reduce(-1) { width, character in
            let (g, thicken) = bold(character)
            return width + (g.first?.count ?? 0) + (thicken ? 2 : 1)
        }
    }

    static func boldText(_ text: String, _ x: Int, _ y: Int, count: Int, _ plot: (Int, Int) -> Void) {
        var cx = x
        for character in text.prefix(count) {
            let (g, thicken) = bold(character)
            Self.plot(g, cx, y) { a, b in
                plot(a, b)
                if thicken { plot(a + 1, b) }
            }
            cx += (g.first?.count ?? 0) + (thicken ? 2 : 1)
        }
    }

    // MARK: Captions

    /// A caption: a bold first line, then small lines below it.
    struct Caption: Sendable {
        let lines: [String]

        static func rowTop(_ index: Int) -> Int { index == 0 ? 0 : 9 + (index - 1) * 7 }
        static func rowHeight(_ index: Int) -> Int { index == 0 ? 7 : 5 }
        static func rowWidth(_ line: String, _ index: Int) -> Int { index == 0 ? InkDemoGlyphs.boldWidth(line) : InkDemoGlyphs.smallWidth(line) }

        /// How many characters each line shows `age` seconds after the caption starts: typed at 30 a
        /// second, a line after the one before.
        func typed(age: Double) -> [Int] {
            var used = 0
            return lines.map { line in
                defer { used += line.count + 2 }
                let lineAge = age - Double(used) / 30
                return lineAge <= 0 ? 0 : min(line.count, Int(lineAge * 30) + 1)
            }
        }
    }
}
