import CoreGraphics
import Foundation
import simd

/// The demo's page: a drawing of a whale on a night sky in one-bit cells, as the first Macintosh drew.
/// The cells lie on the demo screen's own pixels at 2x, three pixels to a cell. `cells(at:reduceMotion:)`
/// draws the page at a story time; it is pure and runs off the main thread.
struct InkDemoSky: Sendable {
    /// One page for every demo: its tables take a few milliseconds to build.
    static let shared = InkDemoSky()

    /// The colours of a lit and an unlit cell: stars on a black sky, or black ink on white paper.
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
    let whale = InkDemoWhale()
    let bodyStars = Self.makeBodyStars()
    /// Faint stars sprinkled over the page.
    private(set) var sprinkle: [(Int, Int)] = []
    /// The sketch's straight lines, a cell each.
    private(set) var sketch: [UInt8] = []
    /// The stars at the sketch's corners, and its eye.
    private(set) var sketchStars: [(Int, Int)] = []
    private(set) var sketchEye = (0, 0)
    /// The whale the sketch fills in to, with its small tail, and with its tail grown. Neither has its eye.
    private(set) var filledIn = WhaleCells(lit: [], solid: [])
    private(set) var fullTail = WhaleCells(lit: [], solid: [])
    private(set) var eyeAtRest = DeskPoint.zero

    init() {
        let page = Self.page, k = Self.pointsToDevice, cell = Double(Self.cell)
        let x0 = Int((page.minX * k).rounded(.down)), y0 = Int((page.minY * k).rounded(.down))
        origin = (x0, y0)
        width = Int(((page.maxX * k - Double(x0)) / cell).rounded(.up))
        height = Int(((page.maxY * k - Double(y0)) / cell).rounded(.up))
        sprinkle = (0..<120).map { n in
            (Int(InkDemoGlyphs.hash(Double(n) * 7.13 + 2) * Double(width)), Int(InkDemoGlyphs.hash(Double(n) * 3.77 + 5) * Double(height)))
        }
        let small = whale.pose(flukes: InkDemoWhale.smallTail)
        filledIn = whaleCells(small)
        fullTail = whaleCells(whale.pose(flukes: 1))
        eyeAtRest = small.eye
        drawSketch(small)
    }

    /// The sketch: a few stars round the whale's outline joined by straight lines, a line for the near
    /// fin, and the eye, a dot of four cells.
    private mutating func drawSketch(_ pose: InkDemoWhale.Pose) {
        let s = InkDemoWhale.smallTail, snout = pose.body[4], end = whale.tail.end
        let corners = [snout, whale.at(0.1, 1), whale.at(0.32, 1), whale.at(0.56, 1), whale.at(0.66, 1.28), whale.at(0.8, 1), end,
                       whale.fluke([21 * s, 64 * s]), whale.fluke([30 * s, 0]), whale.fluke([21 * s, -64 * s]), end,
                       whale.at(0.8, -1), whale.at(0.55, -1), whale.at(0.3, -1), whale.at(0.1, -1), snout]
        let fin = [whale.at(0.34, -1), DeskPoint(600, 574)]
        var lines = [UInt8](repeating: 0, count: width * height)
        let w = width, h = height
        for path in [corners, fin] {
            for k in 1..<path.count {
                let a = cellIndex(path[k - 1]), b = cellIndex(path[k])
                InkDemoGlyphs.line(Double(a.0), Double(a.1), Double(b.0), Double(b.1)) { i, j in
                    if i >= 0, j >= 0, i < w, j < h { lines[j * w + i] = 1 }
                }
            }
        }
        sketch = lines
        sketchStars = ([0, 2, 4, 6, 7, 9, 12, 14].map { corners[$0] } + [fin[1]]).map(cellIndex)
        sketchEye = cellIndex(pose.eye)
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

    /// The page's cells at story time `time`, 1 for a star: each step's change as it stands, the finale's
    /// dither back to the sketch, and with Reduce Motion a still of each step that dithers to the next.
    func cells(at time: TimeInterval, reduceMotion: Bool) -> [UInt8] {
        let moment = InkDemoScript.moment(at: time)
        var progress = moment.progress
        var mixTo: [Double]?
        var mix = 0.0
        if reduceMotion, moment.isLive, let k = moment.comment, progress[k] > 0, progress[k] < 1 {
            var after = progress
            after[k] = 1
            mixTo = after
            mix = InkDemoScript.smooth(0, 0.35, progress[k])
            progress[k] = 0
        }
        if moment.dissolving > 0 {
            mixTo = [0, 0, 0]
            mix = moment.dissolving
        }
        let pointer = InkDemoScript.pointer(moment)
        let frame = Frame(time: moment.loop, look: lookDirection(at: DeskPoint(pointer.x, pointer.y)), live: !reduceMotion)
        var cells = draw(progress, frame)
        if let mixTo, mix > 0 {
            let other = draw(mixTo, frame)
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
        /// Off with Reduce Motion: the whale does not blink and the waves do not roll.
        let live: Bool
    }

    /// When the sketch is filled in, in loop time.
    var filledTime: TimeInterval {
        let times = InkDemoScript.comments[0].times
        return InkDemoScript.starts[0] + times.change + times.changing
    }

    /// Where the eye looks at the pointer, as one of eight directions, or straight ahead when the
    /// pointer is near.
    private func lookDirection(at pointer: DeskPoint) -> (Int, Int) {
        let v = pointer - eyeAtRest
        guard simd_length(v) >= 30 else { return (0, 0) }
        let a = (atan2(v.y, v.x) / (.pi / 4)).rounded() * .pi / 4
        return (Int(cos(a).rounded()), Int(sin(a).rounded()))
    }
}
