import Foundation
import simd

extension InkDemoSky {
    /// One state of the sky: `progress` holds how far each comment's change has got.
    func draw(_ progress: [Double], _ frame: Frame) -> [UInt8] {
        let n = width * height, w = width, h = height
        var cells = [UInt8](repeating: 0, count: n)
        var hidden = [UInt8](repeating: 0, count: n)
        func outside(_ i: Int, _ j: Int) -> Bool { i < 0 || j < 0 || i >= w || j >= h }
        func plot(_ i: Int, _ j: Int, _ value: UInt8 = 1) { if !outside(i, j) { cells[j * w + i] = value } }
        func flip(_ i: Int, _ j: Int) { if !outside(i, j) { cells[j * w + i] ^= 1 } }
        func hide(_ x: Int, _ y: Int, _ bw: Int, _ bh: Int) {
            for j in y..<(y + bh) { for i in x..<(x + bw) where !outside(i, j) { hidden[j * w + i] = 1 } }
        }
        let (p0, p1, p2) = (progress[0], progress[1], progress[2]), t = frame.time, live = frame.live
        let formed = formedTime, whole = p0 >= 0.94
        let pose = whole ? whale.pose(at: t, swimming: p0 >= 1 ? swimming(at: t, live: live) : 0) : nil
        let sinceFormed = ((t - formed).truncatingRemainder(dividingBy: 4.3) + 4.3).truncatingRemainder(dividingBy: 4.3)
        let blinking = live && p0 >= 1 && sinceFormed > 2.6 && sinceFormed < 2.77
        let eyeShut = p0 < 1 || (live && t < formed + 0.35) || blinking
        let whaleCells = pose.map { self.whaleCells($0, eye: eyeShut ? .shut : .open(look: frame.look)) }
        let solid = whaleCells?.solid

        // Captions and the galaxy's box knock the sky out behind them.
        let (hx, hy) = cellIndex(pose?.heart ?? whale.heart), (rx, ry) = cellIndex(whale.heart), box = galaxyBox
        let showsCaptions = frame.keep > 0
        let miraAge = showsCaptions ? captionAge(1, frame, startingAt: 0.7) : -1
        let galaxyAge = showsCaptions ? captionAge(2, frame, startingAt: 0.72) : -1
        let opening = InkDemoScript.clamp(p2 / 0.32)
        let miraCaption = (x: rx - 9, y: ry + 8), galaxyCaption = (x: box.x + box.w + 5, y: box.y + 3)
        typealias Caption = InkDemoGlyphs.Caption
        if miraAge >= 0 {
            for (i, line) in Self.miraCaptionLines.lines.enumerated() {
                let lw = Caption.rowWidth(line, i)
                hide(miraCaption.x - lw - 3, miraCaption.y + Caption.rowTop(i) - 3, lw + 6, Caption.rowHeight(i) + 6)
            }
        }
        if opening >= 1 { hide(box.x - 2, box.y - 2, box.w + 5, box.h + 5) }
        if galaxyAge >= 0 {
            let lines = Self.galaxyCaptionLines.lines, last = lines.count - 1
            let widest = lines.enumerated().map { Caption.rowWidth($0.element, $0.offset) }.max() ?? 0
            hide(galaxyCaption.x - 3, galaxyCaption.y - 3, widest + 6, Caption.rowTop(last) + Caption.rowHeight(last) + 6)
        }
        func sky(_ i: Int, _ j: Int) {
            guard !outside(i, j) else { return }
            let q = j * w + i
            if hidden[q] == 0, solid?[q] ?? 0 == 0 { cells[q] = 1 }
        }

        // The sky: Cetus's stars by brightness, and a fixed sprinkle of faint ones.
        for (i, j) in sprinkle { sky(i, j) }
        for star in skyStars where !(whole && star.underWhale) {
            let (i, j) = star.cell
            if star.magnitude <= 2.2 {
                sky(i, j)
                for a in 1...3 { sky(i + a, j); sky(i - a, j); sky(i, j + a); sky(i, j - a) }
            } else if star.magnitude <= 3.6 {
                for (a, b) in [(0, 0), (1, 0), (-1, 0), (0, 1), (0, -1)] { sky(i + a, j + b) }
            } else if star.magnitude <= 4.4 {
                sky(i, j)
                sky(i + 1, j)
            } else {
                sky(i, j)
            }
        }
        // Step 1: the faint stars leave the sky along curves and become the whale, from the pin outward.
        if !whole {
            for target in gatherTargets {
                let e = InkDemoScript.ease(InkDemoScript.clamp((p0 * 1.25 - target.delay) / 0.45))
                let dx = Double(target.x - target.startX), dy = Double(target.y - target.startY), bow = sin(.pi * e) * target.bow
                sky(Int((InkDemoScript.lerp(Double(target.startX), Double(target.x), e) - dy * bow).rounded()),
                    Int((InkDemoScript.lerp(Double(target.startY), Double(target.y), e) + dx * bow).rounded()))
            }
        }
        if let whaleCells { for q in 0..<n where whaleCells.lit[q] != 0 && hidden[q] == 0 { cells[q] = 1 } }
        if pose != nil, live, p0 >= 1 {
            // The wake: a star slips off a fluke tip every third of a second, drifts back and settles, then goes out.
            let step = 0.32
            var k = Int(((t - 2.6) / step).rounded(.down)) + 1
            while Double(k) * step <= t {
                defer { k += 1 }
                let te = Double(k) * step
                guard te >= formed + 0.5 else { continue }
                let tail = whale.pose(at: te, swimming: swimming(at: te, live: live))
                let tip = tail.fluke(k % 2 != 0 ? InkDemoWhale.flukeTip : DeskPoint(InkDemoWhale.flukeTip.x, -InkDemoWhale.flukeTip.y))
                let age = t - te, f = InkDemoScript.easeOut(min(1, age / 0.9))
                if age > 2.2, Int((age * 12).rounded(.down)) % 2 != 0 { continue }
                let (i, j) = cellIndex(tip + DeskPoint(tail.tail.along.x * 20 + 2, tail.tail.along.y * 20 + 7) * f)
                sky(i, j)
            }
            for (point, age) in spout(at: t, live: live) {
                let (i, j) = cellIndex(point)
                sky(i, j)
                if age < 0.5 { sky(i, j - 1) }
            }
        }

        // Step 2: Mira grows from a small star to a burst of rays, swells with each beat, and lights the body round it.
        let b = InkDemoScript.ease(p1), heart = live ? Self.heartbeat(t) : (phase: 9.0, beat: 0.0), beat = b > 0.72 ? min(1, heart.beat) : 0
        let ray = b > 0.72 ? 5 + Int((2 * beat).rounded()) : 3, clearing = b < 0.2 ? 3 : ray + 2
        if let solid, b > 0.3 {
            let reach = Double(clearing) + 4 + 10 * b + 2 * beat
            for j in -22...22 {
                for i in -22...22 {
                    let d = hypot(Double(i), Double(j)), x = hx + i, y = hy + j
                    guard d >= Double(clearing), d <= reach, !outside(x, y), solid[y * w + x] != 0, hidden[y * w + x] == 0 else { continue }
                    if InkDemoGlyphs.dither(x, y) < 0.55 * b * pow(1 - (d - Double(clearing)) / (reach - Double(clearing)), 1.4) { cells[y * w + x] = 1 }
                }
            }
        }
        if solid != nil {
            for j in -clearing...clearing { for i in -clearing...clearing where i * i + j * j <= clearing * clearing { plot(hx + i, hy + j, 0) } }
        }
        if b < 0.45 {
            for (a, c) in [(0, 0), (1, 0), (-1, 0), (0, 1), (0, -1)] { plot(hx + a, hy + c) }
        } else if b < 0.72 {
            for a in -2...2 { plot(hx + a, hy); plot(hx, hy + a) }
            for (a, c) in [(-1, -1), (1, -1), (-1, 1), (1, 1)] { plot(hx + a, hy + c) }
        } else {
            let diagonal = 3 + Int(beat.rounded())
            for a in -2...2 { for c in -2...2 where abs(a) + abs(c) <= 3 { plot(hx + a, hy + c) } }
            for a in 3...max(3, ray) {
                plot(hx + a, hy); plot(hx - a, hy); plot(hx, hy + a); plot(hx, hy - a)
                if a < 5 { plot(hx + a, hy + 1); plot(hx - a, hy - 1); plot(hx + 1, hy - a); plot(hx - 1, hy + a) }
            }
            for a in 2...diagonal { plot(hx + a, hy + a); plot(hx - a, hy + a); plot(hx + a, hy - a); plot(hx - a, hy - a) }
        }
        if b > 0.72, live {
            let q = (heart.phase - 0.08) / 0.5
            if q > 0, q < 1 {
                InkDemoGlyphs.circle(hx, hy, Int((8 + 12 * q).rounded())) { x, y in
                    if (x + y) % 3 == 0, !outside(x, y), hidden[y * w + x] == 0, solid?[y * w + x] ?? 0 != 0 { plot(x, y) }
                }
            }
        }
        if miraAge >= 0 {
            let typed = Self.miraCaptionLines.typed(age: miraAge)
            for (i, line) in Self.miraCaptionLines.lines.enumerated() {
                let count = Int((Double(typed[i]) * frame.keep).rounded(.down))
                guard count >= 1 else { continue }
                let x = miraCaption.x - Caption.rowWidth(line, i), y = miraCaption.y + Caption.rowTop(i)
                if i == 0 { InkDemoGlyphs.boldText(line, x, y, count: count) { plot($0, $1) } } else { InkDemoGlyphs.smallText(line, x, y, count: count) { plot($0, $1) } }
            }
        }

        // Step 3: zoom rectangles open from the pin, as a 1984 window opens, and the galaxy dissolves in.
        let centre = (x: Double(box.x) + Double(box.w) / 2, y: Double(box.y) + Double(box.h) / 2)
        if opening > 0, opening < 1 {
            for k in 0..<3 {
                let f = InkDemoScript.ease(InkDemoScript.clamp(opening - Double(k) * 0.16))
                guard f > 0, f < 1 else { continue }
                let x0 = Int(InkDemoScript.lerp(centre.x, Double(box.x), f).rounded()), y0 = Int(InkDemoScript.lerp(centre.y, Double(box.y), f).rounded())
                let x1 = Int(InkDemoScript.lerp(centre.x, Double(box.x + box.w - 1), f).rounded())
                let y1 = Int(InkDemoScript.lerp(centre.y, Double(box.y + box.h - 1), f).rounded())
                for x in x0...max(x0, x1) {
                    if (x + y0) % 2 == 0 { flip(x, y0) }
                    if (x + y1) % 2 == 0 { flip(x, y1) }
                }
                if y1 - y0 > 1 {
                    for y in (y0 + 1)..<y1 {
                        if (x0 + y) % 2 == 0 { flip(x0, y) }
                        if (x1 + y) % 2 == 0 { flip(x1, y) }
                    }
                }
            }
        }
        if opening >= 1 {
            for x in box.x..<(box.x + box.w) { plot(x, box.y); plot(x, box.y + box.h - 1); plot(x + 1, box.y + box.h) }
            for y in box.y..<(box.y + box.h) { plot(box.x, y); plot(box.x + box.w - 1, y); plot(box.x + box.w, y + 1) }
            let revealed = live ? InkDemoScript.clamp((p2 - 0.32) / 0.42) : 1
            for j in 2..<(box.h - 2) {
                for i in 2..<(box.w - 2) {
                    let x = box.x + i, y = box.y + j
                    if galaxyLight[j * box.w + i] > InkDemoGlyphs.dither(x, y), InkDemoGlyphs.hash(Double(x) * 73.1 + Double(y) * 151.7) < revealed { plot(x, y) }
                }
            }
        }
        if galaxyAge >= 0 {
            let typed = Self.galaxyCaptionLines.typed(age: galaxyAge)
            for (i, line) in Self.galaxyCaptionLines.lines.enumerated() {
                let count = Int((Double(typed[i]) * frame.keep).rounded(.down))
                guard count >= 1 else { continue }
                let y = galaxyCaption.y + Caption.rowTop(i)
                if i == 0 {
                    InkDemoGlyphs.boldText(line, galaxyCaption.x, y, count: count) { plot($0, $1) }
                } else {
                    InkDemoGlyphs.smallText(line, galaxyCaption.x, y, count: count) { plot($0, $1) }
                }
            }
        }
        return cells
    }

    /// Mira's beat: a strong pulse then a weaker one, every 1.7 s.
    static func heartbeat(_ time: Double) -> (phase: Double, beat: Double) {
        let phase = (time.truncatingRemainder(dividingBy: 1.7) + 1.7).truncatingRemainder(dividingBy: 1.7)
        return (phase, exp(-pow((phase - 0.08) / 0.05, 2)) + 0.6 * exp(-pow((phase - 0.3) / 0.05, 2)))
    }

    /// Soon after the whale is whole it blows a spout of stars, a column and two falling arcs: each
    /// drop's place, and how long it has flown.
    func spout(at time: Double, live: Bool) -> [(DeskPoint, Double)] {
        guard live else { return [] }
        let start = formedTime + 0.8, age = time - start
        guard age >= 0 else { return [] }
        let blow = whale.pose(at: start, swimming: swimming(at: start, live: live)).blow
        return (0..<42).compactMap { k in
            let a = age - Double(k) / 42 * 0.9
            guard a > 0, a <= 1.25 else { return nil }
            let side = Double(k % 3 - 1), up = side != 0 ? 150.0 : 175.0
            let x = blow.x + side * (30 + 10 * InkDemoGlyphs.hash(Double(k) * 2.3)) * a + (InkDemoGlyphs.hash(Double(k) * 5.1) - 0.5) * 3
            return (DeskPoint(x, blow.y - (up * a - 125 * a * a)), a)
        }
    }
}
