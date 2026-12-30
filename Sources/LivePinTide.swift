import CoreGraphics

/// How strong a pin's thinking light is round its rim. The whole rim is faintly lit, and broad brighter patches move
/// round it at different speeds, which drift.
///
/// It is three waves added together. Each fits the rim a whole number of times and its phase only ever advances,
/// so the light has no seam and no moment where it starts over. It is a function of the time since thinking began,
/// so whatever draws it at one moment shows the same light. Places run clockwise from 0, the top, to 1.
struct LivePinTide: Equatable {
    /// Seconds the brightest patch takes to go round.
    var lap: Double
    /// 0 for one steady speed and brightness, to 1.
    var unevenness: Double

    init(_ ui: UITweaks) {
        lap = ui.thinkingPinLap
        unevenness = ui.thinkingPinUnevenness
    }

    private struct Wave {
        /// How many patches it has round the rim, and how many laps of the light one of its own takes.
        let patches, lap: Double
        /// Where in the drift of its speed it starts, in radians.
        let drift: Double
        let weight: Double
        /// How much more it weighs at the top of its swell, how many seconds a swell takes, and where that starts, in radians.
        let swells, every, from: Double
    }

    private static let waves = [
        Wave(patches: 1, lap: 1, drift: 0, weight: 0.62, swells: 0, every: 1, from: 0),
        Wave(patches: 2, lap: 1.6, drift: 1.7, weight: 0.3, swells: 0.22, every: 6.1, from: 0),
        Wave(patches: 3, lap: 0.7, drift: 3.9, weight: 0.16, swells: 0.16, every: 4.9, from: 2),
    ]
    /// How far a wave's speed drifts, over how many seconds, and from where. Their lengths never line up, so no two laps are alike.
    private static let drifts: [(much: Double, every: Double, from: Double)] = [(0.42, 3.1, 0.4), (0.28, 1.83, 2.1), (0.22, 5.37, 4)]
    /// Where the waves' crests meet while the light stands still: the upper left.
    private static let stillAt = 0.88
    private static let faintest = 0.06, brightest = 0.92
    /// The higher, the narrower the bright patches.
    private static let sharpness = 2.6

    /// How many places `strengths` answers for.
    static let places = 96

    /// How strong the light is at `places` even places round the rim, `time` seconds into thinking, or as it stands still with nil.
    func strengths(at time: Double?) -> [Double] {
        let waves = Self.waves.map { wave in
            (patches: wave.patches, turned: time.map { turned(wave, at: $0) } ?? Self.stillAt, weight: wave.weight + unevenness * wave.swells * Self.swell(wave, at: time))
        }
        return (0..<Self.places).map { index in
            let place = Double(index) / Double(Self.places)
            let sum = waves.reduce(0) { $0 + $1.weight * cos(2 * .pi * $1.patches * (place - $1.turned)) }
            return Self.faintest + (Self.brightest - Self.faintest) * pow(min(max(0.46 + 0.5 * sum, 0), 1), Self.sharpness)
        }
    }

    /// How many times `wave` has gone round.
    private func turned(_ wave: Wave, at time: Double) -> Double {
        let drifted = Self.drifts.reduce(time) { sum, drift in
            let speed = 2 * .pi / drift.every, from = drift.from + wave.drift
            return sum + unevenness * drift.much * (sin(speed * time + from) - sin(from)) / speed
        }
        return drifted / (lap * wave.lap)
    }

    /// 0 to 1, and halfway while the light stands still.
    private static func swell(_ wave: Wave, at time: Double?) -> Double {
        time.map { 0.5 + 0.5 * sin(2 * .pi * $0 / wave.every + wave.from) } ?? 0.5
    }
}

extension LivePinTide {
    /// The strengths each drawing of the light shows (`LivePinLight`): the faint light and the strong.
    static let shown = [0...0.35, 0.35...1]
    /// Core Animation plays the tide in pieces this many seconds long.
    static let piece: CFTimeInterval = 4
    private static let steps = 60

    /// The piece that `time`, in seconds into thinking, is in.
    static func piece(at time: Double) -> Int { Int((time / piece).rounded(.down)) }

    /// Every light shows the same moment, so they share the pictures of the pieces that play and come next.
    @MainActor private static var made: (tide: LivePinTide, pieces: [Int: Task<[[CGImage]], Never>])?

    /// The masks over the piece `index`, for each of `shown`. They are made off the main thread, once for all the lights.
    @MainActor func masks(over index: Int) async -> [[CGImage]] {
        var pieces = Self.made?.tide == self ? Self.made?.pieces ?? [:] : [:]
        pieces = pieces.filter { $0.key >= index - 1 }
        let making = pieces[index] ?? Task.detached(priority: .userInitiated) { makeMasks(over: index) }
        pieces[index] = making
        Self.made = (self, pieces)
        return await making.value
    }

    private func makeMasks(over index: Int) -> [[CGImage]] {
        let strengths = (0...Self.steps).map { self.strengths(at: (Double(index) + Double($0) / Double(Self.steps)) * Self.piece) }
        return Self.shown.map { range in strengths.compactMap { Self.mask(of: $0, showing: range) } }
    }

    /// How many pixels a mask is wide. The light changes slowly round the rim, so few are enough at any size.
    private static let side = 48
    /// Where each of a mask's pixels is round its middle, in places of `strengths`.
    private static let turns: [Float] = (0..<side * side).map { pixel in
        let x = Double(pixel % side) + 0.5 - Double(side) / 2, y = Double(pixel / side) + 0.5 - Double(side) / 2
        let turned = atan2(x, -y) / (2 * .pi)
        return Float((turned < 0 ? turned + 1 : turned) * Double(places))
    }

    /// How much of the light in `range` shows where it is `strength` strong, 0 to 1. It eases in from nothing, so a patch has no edge.
    static func share(of strength: Double, in range: ClosedRange<Double>) -> Double {
        let x = min(max((strength - range.lowerBound) / (range.upperBound - range.lowerBound), 0), 1)
        return pow(x * x * (3 - 2 * x), 0.6)
    }

    /// A picture whose alpha is how much of the light in `range` shows at each place round its middle.
    static func mask(of strengths: [Double], showing range: ClosedRange<Double>) -> CGImage? {
        var alphas = strengths.map { Float(255 * share(of: $0, in: range)) }
        alphas.append(alphas[0])
        let picture = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side, space: CGColorSpaceCreateDeviceGray(),
                                bitmapInfo: CGImageAlphaInfo.alphaOnly.rawValue)
        guard let picture, let pixels = picture.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
        for (pixel, turn) in turns.enumerated() {
            let before = min(Int(turn), places - 1)
            pixels[pixel] = UInt8(alphas[before] + (alphas[before + 1] - alphas[before]) * (turn - Float(before)) + 0.5)
        }
        return picture.makeImage()
    }
}
