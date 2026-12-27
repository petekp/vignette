import Foundation

extension InkDemoSky {
    /// The rows of waves the third comment adds, in desktop points down the page.
    static let waveRows: [Double] = [690, 716, 742]
    /// How many cells a second the waves drift sideways.
    static let waveDrift = 3

    /// One state of the page: `progress` holds how far each comment's change has got.
    func draw(_ progress: [Double], _ frame: Frame) -> [UInt8] {
        let n = width * height, w = width, h = height
        var cells = [UInt8](repeating: 0, count: n)
        func outside(_ i: Int, _ j: Int) -> Bool { i < 0 || j < 0 || i >= w || j >= h }
        func plot(_ i: Int, _ j: Int) { if !outside(i, j) { cells[j * w + i] = 1 } }
        let (p0, p1, p2) = (progress[0], progress[1], progress[2])
        let filled = p0 >= 1

        // Step 1: stars sweep over the sketch from the snout to the tail, and its lines go where they pass.
        let reach = p0 * 1.18
        func passed(_ i: Int, _ j: Int) -> Bool { reach > (desk(i, j).x - 100) / 520 + 0.12 * InkDemoGlyphs.dither(i, j) }
        // Step 2: the small tail grows a little past full size and settles.
        let tail = InkDemoWhale.smallTail + (1 - InkDemoWhale.smallTail) * InkDemoScript.back(p1, overshoot: 1.4)
        let whale = filled ? whaleCells(flukes: tail) : nil

        func hidesSky(_ q: Int, _ i: Int, _ j: Int) -> Bool {
            if let whale { return whale.solid[q] != 0 }
            return filledIn.solid[q] != 0 && passed(i, j)
        }
        for (i, j) in sprinkle where !outside(i, j) && !hidesSky(j * w + i, i, j) { cells[j * w + i] = 1 }

        if let whale {
            for q in 0..<n where whale.lit[q] != 0 { cells[q] = 1 }
            let sinceFilled = ((frame.time - filledTime).truncatingRemainder(dividingBy: 4.3) + 4.3).truncatingRemainder(dividingBy: 4.3)
            let blinking = frame.live && sinceFilled > 2.6 && sinceFilled < 2.77
            drawEye(&cells, blinking ? .shut : .open(look: frame.look))
        } else {
            for q in 0..<n {
                let i = q % w, j = q / w
                if passed(i, j) ? filledIn.lit[q] != 0 : sketch[q] != 0 { cells[q] = 1 }
            }
            for (i, j) in sketchStars where !passed(i, j) {
                for (a, b) in StarShape.small.cells { plot(i + a, j + b) }
            }
            let (ex, ey) = sketchEye
            if passed(ex, ey) {
                drawEye(&cells, .open(look: (0, 0)))
            } else {
                for (a, b) in [(0, 0), (1, 0), (0, 1), (1, 1)] { plot(ex + a, ey + b) }
            }
        }

        // Step 3: rows of waves roll out from the pin's column to both sides, drifting as they go.
        if p2 > 0 {
            let centre = cellIndex(DeskPoint(InkDemoScript.wavesPin.x, InkDemoScript.wavesPin.y)).0
            let reach = Double(max(centre, w - centre) + 6) * InkDemoScript.ease(p2)
            // Counted in whole picture steps: the loop time is a step's time less a little after wrapping round the
            // loop's length, and rounding that down would make some drift steps a picture step late.
            let step = Int((frame.time * InkDemoScript.pictureRate).rounded())
            let drift = frame.live ? step / (Int(InkDemoScript.pictureRate) / Self.waveDrift) : 0
            let period = 16
            for (r, y) in Self.waveRows.enumerated() {
                let row = cellIndex(DeskPoint(0, y)).1, offset = r * 8 + (r % 2 != 0 ? -drift : drift)
                for i in 0..<w where Double(abs(i - centre)) <= reach {
                    let phase = ((i + offset) % period + period) % period, u = Double(phase) / Double(period)
                    let crest = Int((4 * pow(sin(.pi * u), 0.6)).rounded())
                    plot(i, row - crest)
                    if u > 0.42, u < 0.52 { plot(i, row - crest - 1) }
                    if u > 0.3, u < 0.7, (i + offset) % 3 == 0 { plot(i, row - crest + 3) }
                }
            }
        }
        return cells
    }
}
