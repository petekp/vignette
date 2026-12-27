import Accelerate
import CoreGraphics
import Foundation

/// The veil over a room, cut into tiles that never overlap: flat plates where the dark is whole, nothing where the page
/// is clear, and parts of one small picture where the dark changes. The picture holds each stretch the dark does not
/// change along once, and the tile stretches it.
struct LiveVeilPicture {
    struct Tile: Equatable {
        var frame: CGRect
        /// The part of the picture it shows, in unit coordinates.
        var part: CGRect
    }

    let plates: [CGRect]
    let tiles: [Tile]
    let texels: Texels

    /// `last` is the picture before this one. A drag leaves most of them the same, so nothing is drawn again.
    init(_ opening: LiveVeilOpening, over room: CGRect, last: Texels? = nil) {
        let areas = opening.areas(in: room)
        let columns = Axis(areas.map { ($0.minX, $0.maxX) }, from: room.minX, to: room.maxX)
        let rows = Axis(areas.map { ($0.minY, $0.maxY) }, from: room.minY, to: room.maxY)
        if let last, last.columns == columns.squares, last.rows == rows.squares {
            texels = last
        } else {
            texels = Texels(columns: columns.squares, rows: rows.squares, width: columns.count, height: rows.count)
        }
        (plates, tiles) = Self.cut(columns, rows, texels)
    }

    // MARK: The bands

    /// One way across the room, in bands along which the dark either changes or stays as it is.
    struct Axis {
        struct Band {
            var from: CGFloat
            var to: CGFloat
            /// Its texels in the picture: one a point where the dark changes, else one.
            var texels: Range<Int>
            var changes: Bool
        }

        private(set) var bands: [Band] = []
        /// For each box, the squared distance to it along this axis at each texel, no further than the dark reaches.
        private(set) var squares: [[Float]] = []
        private(set) var count = 0

        /// Bands closer than this are one.
        private static let least: CGFloat = 2

        init(_ spans: [(low: CGFloat, high: CGFloat)], from start: CGFloat, to end: CGFloat) {
            let reach = LiveVeilOpening.reach
            let slopes = spans.flatMap { [($0.low - reach, $0.low), ($0.high, $0.high + reach)] }.sorted { $0.0 < $1.0 }
            var changing: [(CGFloat, CGFloat)] = []
            for slope in slopes {
                if let last = changing.last, slope.0 - last.1 < Self.least {
                    changing[changing.count - 1].1 = max(last.1, slope.1)
                } else {
                    changing.append(slope)
                }
            }
            var at = min(start, changing.first?.0 ?? start)
            for (low, high) in changing {
                add(from: at, to: low, changes: false)
                add(from: low, to: high, changes: true)
                at = high
            }
            add(from: at, to: end, changes: false)
            squares = spans.map { span in
                bands.flatMap { band in
                    band.texels.map { texel in
                        let at = band.from + (CGFloat(texel - band.texels.lowerBound) + 0.5) * (band.to - band.from) / CGFloat(band.texels.count)
                        let distance = min(max(span.low - at, at - span.high, 0), reach)
                        // Rounded, so that a drag's own rounding does not make the same picture look new.
                        let rounded = Float((distance * 64).rounded() / 64)
                        return rounded * rounded
                    }
                }
            }
        }

        private mutating func add(from: CGFloat, to: CGFloat, changes: Bool) {
            guard to > from else { return }
            let texels = changes ? Int((to - from).rounded(.up)) : 1
            bands.append(Band(from: from, to: to, texels: count..<(count + texels), changes: changes))
            count += texels
        }

        /// The band's part of the picture. A band the dark does not change along shows the middle of its one texel,
        /// so that no neighbour is smoothed into it.
        func part(of band: Band) -> (from: CGFloat, length: CGFloat) {
            guard !band.changes else { return (CGFloat(band.texels.lowerBound) / CGFloat(count), CGFloat(band.texels.count) / CGFloat(count)) }
            return ((CGFloat(band.texels.lowerBound) + 0.49) / CGFloat(count), 0.02 / CGFloat(count))
        }
    }

    // MARK: The picture

    /// The picture's darkness, and what it was worked out from.
    struct Texels {
        let columns: [[Float]]
        let rows: [[Float]]
        let width: Int
        /// 0 is clear and 255 whole, row by row from the top.
        let darkness: [UInt8]
        let image: CGImage?

        /// One pixel a point: the edge is a slope `LiveVeilOpening.softness` wide, which a Retina screen's smoothing fills in.
        fileprivate init(columns: [[Float]], rows: [[Float]], width: Int, height: Int) {
            self.columns = columns
            self.rows = rows
            self.width = width
            var darkness = [UInt8](repeating: 0, count: width * height)
            var room = [Float](repeating: 0, count: width * 3)
            darkness.withUnsafeMutableBufferPointer { darkness in
                room.withUnsafeMutableBufferPointer { room in
                    guard let start = darkness.baseAddress, let dark = room.baseAddress else { return }
                    let one = dark + width, squares = one + width
                    for y in 0..<height {
                        Self.fill(dark, one: one, squares: squares, columns: columns, down: rows.map { $0[y] }, count: vDSP_Length(width))
                        var whole: Float = 255
                        vDSP_vsmul(dark, 1, &whole, one, 1, vDSP_Length(width))
                        vDSP_vfixru8(one, 1, start + y * width, 1, vDSP_Length(width))
                    }
                }
            }
            self.darkness = darkness
            image = Self.image(of: darkness, width: width, height: height)
        }

        /// One row's darkness, 0 to 1, into `dark`, as `LiveVeilOpening.darkness` has it. `down` is each box's squared
        /// distance to the row. `one` and `squares` are room to work in.
        private static func fill(_ dark: UnsafeMutablePointer<Float>, one: UnsafeMutablePointer<Float>, squares: UnsafeMutablePointer<Float>,
                                 columns: [[Float]], down: [Float], count: vDSP_Length) {
            let far = Float(LiveVeilOpening.reach * LiveVeilOpening.reach)
            var whole: Float = 1
            vDSP_vfill(&whole, dark, 1, count)
            for box in down.indices where down[box] < far {
                var down = down[box]
                vDSP_vsadd(columns[box], 1, &down, squares, 1, count)
                darken(squares, into: one, count: count)
                vDSP_vmul(dark, 1, one, 1, dark, 1, count)
            }
        }

        /// The darkness at each of `squares`, squared distances, which it uses up. It is `LiveVeilOpening.smoothstep`.
        private static func darken(_ squares: UnsafeMutablePointer<Float>, into dark: UnsafeMutablePointer<Float>, count: vDSP_Length) {
            var size = Int32(count)
            vvsqrtf(squares, squares, &size)
            var perPoint = Float(1 / LiveVeilOpening.softness), start = Float(-LiveVeilOpening.margin / LiveVeilOpening.softness)
            vDSP_vsmsa(squares, 1, &perPoint, &start, squares, 1, count)
            var low: Float = 0, high: Float = 1, minusTwo: Float = -2, three: Float = 3
            vDSP_vclip(squares, 1, &low, &high, squares, 1, count)
            vDSP_vsq(squares, 1, dark, 1, count)
            vDSP_vsmsa(squares, 1, &minusTwo, &three, squares, 1, count)
            vDSP_vmul(dark, 1, squares, 1, dark, 1, count)
        }

        /// The veil's colour at each darkness, premultiplied.
        private static let shades: [[UInt8]] = (LiveVeilDrawing.shade + [255]).map { shade in
            (0...255).map { UInt8((Double(shade) * Double($0) / 255).rounded()) }
        }

        private static func image(of darkness: [UInt8], width: Int, height: Int) -> CGImage? {
            var pixels = Data(count: darkness.count * 4), planes = darkness + darkness + darkness + darkness
            let size = darkness.count, across = vImagePixelCount(width), down = vImagePixelCount(height)
            planes.withUnsafeMutableBytes { planes in
                pixels.withUnsafeMutableBytes { pixels in
                    guard let start = planes.baseAddress else { return }
                    var sources = shades.indices.map { vImage_Buffer(data: start + $0 * size, height: down, width: across, rowBytes: width) }
                    for channel in shades.indices {
                        var plane = sources[channel]
                        vImageTableLookUp_Planar8(&plane, &sources[channel], shades[channel], vImage_Flags(kvImageNoFlags))
                    }
                    var red = sources[0], green = sources[1], blue = sources[2], alpha = sources[3]
                    var whole = vImage_Buffer(data: pixels.baseAddress, height: down, width: across, rowBytes: width * 4)
                    // Named for ARGB, it takes the planes in the order they lie in memory.
                    vImageConvert_Planar8toARGB8888(&red, &green, &blue, &alpha, &whole, vImage_Flags(kvImageNoFlags))
                }
            }
            guard let provider = CGDataProvider(data: pixels as CFData), let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
            return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4, space: space,
                           bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                           provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
        }
    }

    // MARK: The tiles

    private enum Shade { case clear, whole, changing }

    /// Cuts the room where the bands meet. Plates side by side, and equal rows of them, become one.
    private static func cut(_ columns: Axis, _ rows: Axis, _ texels: Texels) -> (plates: [CGRect], tiles: [Tile]) {
        var plates: [CGRect] = [], tiles: [Tile] = [], above: [Int] = []
        for row in rows.bands {
            var run: (from: CGFloat, to: CGFloat)?
            var here: [Int] = []
            func endRun() {
                guard let ended = run else { return }
                run = nil
                let plate = CGRect(x: ended.from, y: row.from, width: ended.to - ended.from, height: row.to - row.from)
                let match = above.first { plates[$0].minX == plate.minX && plates[$0].maxX == plate.maxX }
                if let match {
                    plates[match].size.height = row.to - plates[match].minY
                    here.append(match)
                } else {
                    plates.append(plate)
                    here.append(plates.count - 1)
                }
            }
            for column in columns.bands {
                switch shade(of: column.texels, row.texels, in: texels) {
                case .whole: run = (run?.from ?? column.from, column.to)
                case .clear: endRun()
                case .changing:
                    endRun()
                    let x = columns.part(of: column), y = rows.part(of: row)
                    tiles.append(Tile(frame: CGRect(x: column.from, y: row.from, width: column.to - column.from, height: row.to - row.from),
                                      part: CGRect(x: x.from, y: y.from, width: x.length, height: y.length)))
                }
            }
            endRun()
            above = here
        }
        return (plates, tiles)
    }

    private static func shade(of columns: Range<Int>, _ rows: Range<Int>, in texels: Texels) -> Shade {
        texels.darkness.withUnsafeBufferPointer { darkness in
            guard let first = darkness.baseAddress.map({ $0[rows.lowerBound * texels.width + columns.lowerBound] }), first == 0 || first == 255 else { return .changing }
            for row in rows {
                let start = darkness.baseAddress.map { $0 + row * texels.width + columns.lowerBound }
                guard let start, start.pointee == first, memcmp(start, start + 1, columns.count - 1) == 0 else { return .changing }
            }
            return first == 0 ? .clear : .whole
        }
    }
}
