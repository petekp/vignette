import CoreGraphics
import Foundation
import simd

/// The demo's page: a night sky in one-bit cells, as the first Macintosh drew. The cells lie on the
/// demo screen's own pixels at 2x, three pixels to a cell. `cells(at:reduceMotion:)` draws the sky at
/// a story time; it is pure and runs off the main thread.
struct InkDemoSky: Sendable {
    /// The colours of a lit and an unlit cell: stars on a black sky, or black ink on white paper.
    /// One sky for every demo: its tables take a few milliseconds to build.
    static let shared = InkDemoSky()

    static let starColor: UInt8 = 255
    static let skyColor: UInt8 = 0

    /// A cell's side, in pixels at 2x.
    static let cell = 3
    /// Desktop points to pixels at 2x on the 376 pt screen.
    static let pointsToDevice = 2 * 376 / 1200.0
    /// The browser window's page, under its title bar, in desktop points.
    static let page = CGRect(x: 30, y: 104, width: 1140, height: 660)

    let width: Int
    let height: Int
    /// The first cell's top left, in pixels at 2x on the screen.
    let origin: (x: Int, y: Int)
    let whale: InkDemoWhale
    let bodyStars: [BodyStar]
    let skyStars: [SkyStar]
    /// Faint stars sprinkled over the page.
    let sprinkle: [(Int, Int)]
    /// Where each of the whale's cells at rest flies in from.
    let gatherTargets: [Target]
    let galaxyBox: (x: Int, y: Int, w: Int, h: Int)
    /// The galaxy's light in each cell of its box, 0 to 1.
    let galaxyLight: [Double]
    private let eyeAtRest: DeskPoint

    struct SkyStar: Sendable {
        let cell: (Int, Int)
        let magnitude: Double
        /// Within reach of the whale as it swims: the whale takes this star once it is whole, so the
        /// star never shows in part at its edge or blinks as the whale moves past.
        let underWhale: Bool
    }

    struct Target: Sendable {
        let x: Int, y: Int, startX: Int, startY: Int, bow: Double, delay: Double
    }

    private static let mira = sky(ra: 34.84, dec: -2.98)
    static let miraCaptionLines = InkDemoGlyphs.Caption(lines: ["MIRA", "A PULSING STAR"])
    static let galaxyCaptionLines = InkDemoGlyphs.Caption(lines: ["M74", "SPIRAL GALAXY", "32 MILLION", "LIGHT-YEARS"])

    /// A star's place on the page from its J2000 right ascension and declination, in degrees.
    private static func sky(ra: Double, dec: Double) -> DeskPoint {
        let k = 14 * 0.86, ra = ra > 180 ? ra - 360 : ra
        return DeskPoint(600 + (25.2 - ra) * k, 490 + (-5 - dec) * k)
    }

    /// Cetus's named stars, then its neighbours: right ascension, declination and magnitude.
    private static let catalogue: [(Double, Double, Double)] = [
        (45.57, 4.09, 2.5), (44.93, 8.91, 4.7), (41.24, 10.11, 4.3), (37.04, 8.46, 4.3), (38.97, 5.59, 4.9), (40.83, 3.24, 3.5), (39.87, 0.33, 4.1),
        (27.86, -10.33, 3.7), (21.01, -8.18, 3.6), (17.15, -10.18, 3.4), (4.86, -8.82, 3.6), (10.9, -17.99, 2.0), (26.02, -15.94, 3.5),
        (30.0, -21.08, 4.0), (41.03, -13.86, 4.2), (39.87, -11.87, 4.8), (38.0, -15.24, 4.7), (36.5, -12.29, 4.9),
        (28.66, 20.81, 2.6), (28.38, 19.29, 3.9), (30.51, 2.76, 3.8), (22.87, 15.35, 3.6), (26.35, 9.16, 4.3), (15.74, 7.89, 4.3), (12.17, 7.59, 4.4),
        (18.44, 7.58, 4.9), (-0.17, 6.86, 4.0), (-5.0, 5.63, 4.1), (-10.71, 3.28, 3.7), (-11.4, 1.26, 4.9), (-4.6, 1.78, 4.5), (-8.3, 6.38, 4.3),
        (-13.6, 5.38, 5.0), (3.31, 15.18, 2.8), (-13.8, 15.21, 2.5), (-19.25, 10.83, 3.4), (-15.6, -29.62, 1.2), (-16.3, -15.82, 3.3),
        (-28.6, -0.32, 3.0), (-37.1, -5.57, 2.9), (-16.6, -7.58, 3.7), (14.65, -29.36, 4.3), (44.11, -8.9, 3.9), (53.23, -9.46, 3.7),
        (41.28, -18.57, 4.5), (42.76, -21.0, 4.8), (45.6, -23.6, 4.1), (49.88, -21.76, 3.7), (53.45, -21.63, 4.3),
    ]

    init() {
        self = InkDemoSky(gridOnly: ()).withTables()
    }

    /// The grid and the whale, with the tables still empty.
    private init(gridOnly: Void) {
        let page = Self.page, k = Self.pointsToDevice, cell = Double(Self.cell)
        let x0 = Int((page.minX * k).rounded(.down)), y0 = Int((page.minY * k).rounded(.down))
        origin = (x0, y0)
        width = Int(((page.maxX * k - Double(x0)) / cell).rounded(.up))
        height = Int(((page.maxY * k - Double(y0)) / cell).rounded(.up))
        whale = InkDemoWhale(heart: Self.mira)
        bodyStars = Self.makeBodyStars()
        skyStars = []
        sprinkle = []
        gatherTargets = []
        galaxyBox = (0, 0, 0, 0)
        galaxyLight = []
        eyeAtRest = .zero
    }

    private init(copying sky: InkDemoSky, stars: [SkyStar], field: [(Int, Int)], targets: [Target], galaxyBox: (x: Int, y: Int, w: Int, h: Int),
                 galaxy: [Double], eyeAtRest: DeskPoint) {
        width = sky.width
        height = sky.height
        origin = sky.origin
        whale = sky.whale
        bodyStars = sky.bodyStars
        skyStars = stars
        sprinkle = field
        gatherTargets = targets
        self.galaxyBox = galaxyBox
        galaxyLight = galaxy
        self.eyeAtRest = eyeAtRest
    }

    /// The tables built from the grid: the stars' cells, the whale's cells at rest and where each flies
    /// in from, and the galaxy's light.
    private func withTables() -> InkDemoSky {
        let page = Self.page.insetBy(dx: 6, dy: 6)
        let rest = whale.pose(at: 0, swimming: 0)
        let restCells = whaleCells(rest, eye: .shut)
        let reach = 7
        func underWhale(_ c: (Int, Int)) -> Bool {
            for b in -reach...reach {
                for a in -reach...reach {
                    let x = c.0 + a, y = c.1 + b
                    if x >= 0, y >= 0, x < width, y < height, restCells.solid[y * width + x] != 0 { return true }
                }
            }
            return false
        }
        let stars = Self.catalogue.map { (Self.sky(ra: $0.0, dec: $0.1), $0.2) }
            .filter { page.contains(CGPoint(x: $0.0.x, y: $0.0.y)) }
            .map { star in let c = cellIndex(star.0); return SkyStar(cell: c, magnitude: star.1, underWhale: underWhale(c)) }
        let field = (0..<120).map { n in
            (Int(InkDemoGlyphs.hash(Double(n) * 7.13 + 2) * Double(width)), Int(InkDemoGlyphs.hash(Double(n) * 3.77 + 5) * Double(height)))
        }
        let lit = restCells.lit
        let click = cell(DeskPoint(InkDemoScript.whalePin.x, InkDemoScript.whalePin.y))
        let cells = lit.indices.filter { lit[$0] != 0 }.map { (x: $0 % width, y: $0 / width) }
        let farthest = cells.map { hypot(Double($0.x) - click.x, Double($0.y) - click.y) }.max() ?? 1
        let targets = cells.enumerated().map { n, c in
            let n = Double(n)
            return Target(x: c.x, y: c.y, startX: Int(InkDemoGlyphs.hash(n * 1.71 + 0.3) * Double(width)),
                          startY: Int(InkDemoGlyphs.hash(n * 2.33 + 0.9) * Double(height)), bow: (InkDemoGlyphs.hash(n * 5.9) - 0.5) * 0.5,
                          delay: 0.6 * hypot(Double(c.x) - click.x, Double(c.y) - click.y) / farthest + 0.12 * InkDemoGlyphs.hash(n * 3.1))
        }
        let g = cellIndex(DeskPoint(InkDemoScript.galaxyPin.x, InkDemoScript.galaxyPin.y))
        let box = (x: g.0 - 33, y: g.1 - 22, w: 67, h: 45)
        var light: [Double] = []
        for j in 0..<box.h {
            for i in 0..<box.w { light.append(Self.spiralLight((Double(i) - Double(box.w) / 2 + 0.5) * 0.82, (Double(j) - Double(box.h) / 2 + 0.5) * 0.82)) }
        }
        return InkDemoSky(copying: self, stars: stars, field: field, targets: targets, galaxyBox: box, galaxy: light, eyeAtRest: rest.eye)
    }

    /// A face-on spiral in cells: two logarithmic arms about two cells wide, a bright core and a faint disc.
    private static func spiralLight(_ dx: Double, _ dy: Double) -> Double {
        let r = hypot(dx, dy), phi = atan2(dy, dx) - 2.75 * log(max(0.5, r) / 2.5)
        var d = phi.truncatingRemainder(dividingBy: .pi)
        if d < 0 { d += .pi }
        d = min(d, .pi - d)
        let s = InkDemoScript.smooth
        let arm = exp(-pow(d * r / 2.1, 2)) * s(2, 4, r) * (1 - s(15, 20, r))
        return InkDemoScript.clamp(1.6 * exp(-r / 1.7) + 0.95 * arm + 0.13 * exp(-r / 8) * (1 - s(16, 20, r)))
    }

    // MARK: Cells

    /// `point`, in cells from the first cell's top left.
    func cell(_ point: DeskPoint) -> (x: Double, y: Double) {
        let k = Self.pointsToDevice, c = Double(Self.cell)
        return ((point.x * k - Double(origin.x)) / c, (point.y * k - Double(origin.y)) / c)
    }

    func cellIndex(_ point: DeskPoint) -> (Int, Int) {
        let c = cell(point)
        return (Int(c.x.rounded(.down)), Int(c.y.rounded(.down)))
    }

    /// The middle of cell `i`, `j`, in desktop points.
    func desk(_ i: Int, _ j: Int) -> DeskPoint {
        let k = Self.pointsToDevice, c = Double(Self.cell)
        return [((Double(i) + 0.5) * c + Double(origin.x)) / k, ((Double(j) + 0.5) * c + Double(origin.y)) / k]
    }

    // MARK: Drawing

    /// The sky's cells at story time `time`, 1 for a star: each step's change as it stands, the finale's
    /// dither back to the start, and with Reduce Motion a still of each step that dithers to the next.
    func cells(at time: TimeInterval, reduceMotion: Bool) -> [UInt8] {
        let moment = InkDemoScript.moment(at: time)
        var progress = moment.progress
        var mixTo: [Double]?
        var mix = 0.0
        var captions = progress
        var targetKeep = 1.0
        if reduceMotion, moment.isLive, let k = moment.comment, progress[k] > 0, progress[k] < 1 {
            var after = progress
            after[k] = 1
            mixTo = after
            mix = InkDemoScript.smooth(0, 0.35, progress[k])
            progress[k] = 0
            captions = mix > 0.5 ? after : progress
        }
        if moment.dissolving > 0 {
            mixTo = [0, 0, 0]
            mix = moment.dissolving
            captions = moment.progress
            // The start's sky has no captions, so they dither away with the rest.
            targetKeep = 0
        }
        let pointer = InkDemoScript.pointer(moment)
        let look = progress[0] >= 1 ? lookDirection(at: DeskPoint(pointer.x, pointer.y), galaxy: progress[2]) : (0, 0)
        let frame = Frame(time: moment.loop, look: look, captions: captions, keep: 1, live: !reduceMotion)
        var cells = draw(progress, frame)
        if let mixTo, mix > 0 {
            let other = draw(mixTo, Frame(time: frame.time, look: frame.look, captions: captions, keep: targetKeep, live: frame.live))
            for q in cells.indices where InkDemoGlyphs.dither(q % width, q / width) < mix { cells[q] = other[q] }
        }
        return cells
    }

    /// The cells as a picture, a pixel to a cell.
    func image(_ cells: [UInt8]) -> CGImage? {
        let bytes = cells.map { $0 != 0 ? Self.starColor : Self.skyColor }
        guard let provider = CGDataProvider(data: Data(bytes) as CFData) else { return nil }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(),
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue), provider: provider, decode: nil, shouldInterpolate: false,
                       intent: .defaultIntent)
    }

    struct Frame {
        /// Loop time.
        let time: TimeInterval
        let look: (Int, Int)
        /// The progress the captions follow, and the share of their characters they keep.
        let captions: [Double]
        let keep: Double
        /// Off with Reduce Motion: the whale does not swim, blink or blow, and Mira does not beat.
        let live: Bool
    }

    /// When the whale is whole, in loop time.
    var formedTime: TimeInterval {
        let times = InkDemoScript.comments[0].times
        return InkDemoScript.starts[0] + times.change + times.changing
    }

    func swimming(at time: TimeInterval, live: Bool) -> Double {
        guard live else { return 0 }
        let times = InkDemoScript.comments[0].times, start = InkDemoScript.starts[0] + times.change + times.changing * 0.95
        return InkDemoScript.smooth(start, start + 1.2, time)
    }

    /// Where the eye looks, as one of eight directions or straight ahead: at the pointer, and at the
    /// galaxy once it opens.
    private func lookDirection(at pointer: DeskPoint, galaxy: Double) -> (Int, Int) {
        let target = galaxy > 0.3 ? DeskPoint(InkDemoScript.galaxyPin.x, InkDemoScript.galaxyPin.y) : pointer
        let v = target - eyeAtRest
        guard simd_length(v) >= 30 else { return (0, 0) }
        let a = (atan2(v.y, v.x) / (.pi / 4)).rounded() * .pi / 4
        return (Int(cos(a).rounded()), Int(sin(a).rounded()))
    }

    /// Seconds since a comment's caption started, once its change has passed `startingAt`; -1 before.
    func captionAge(_ k: Int, _ frame: Frame, startingAt start: Double) -> Double {
        let p = frame.captions[k]
        guard p > start else { return -1 }
        guard frame.live else { return 99 }
        let times = InkDemoScript.comments[k].times
        if p < 1 { return (p - start) * times.changing }
        return (1 - start) * times.changing + max(0, frame.time - (InkDemoScript.starts[k] + times.change + times.changing))
    }
}
