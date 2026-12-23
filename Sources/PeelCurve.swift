import simd

/// A smooth curve through keys. It is flat where two keys hold the same value and never passes a key
/// it should not, so a hold in the peel is a hold.
struct PeelCurve {
    private let times: [Double]
    private let values: [Double]
    private let slopes: [Double]

    init(_ keys: [(time: Double, value: Double)], startSlope: Double? = nil, endSlope: Double? = nil) {
        precondition(keys.count > 1, "a curve needs two keys")
        let times = keys.map(\.time), values = keys.map(\.value)
        let steps = zip(values.dropFirst(), values).map(-), lengths = zip(times.dropFirst(), times).map(-)
        let chords = zip(steps, lengths).map(/)
        self.times = times
        self.values = values
        slopes = keys.indices.map { index in
            if index == 0 { return startSlope ?? chords[0] }
            if index == keys.count - 1 { return endSlope ?? chords[index - 1] }
            let before = chords[index - 1], after = chords[index]
            guard before * after > 0 else { return 0 }
            let nearBefore = 2 * lengths[index] + lengths[index - 1], nearAfter = lengths[index] + 2 * lengths[index - 1]
            return (nearBefore + nearAfter) / (nearBefore / before + nearAfter / after)
        }
    }

    func callAsFunction(_ time: Double) -> Double {
        if time <= times[0] { return values[0] }
        guard let next = times.firstIndex(where: { time < $0 }) else { return values[values.count - 1] }
        let index = next - 1, length = times[next] - times[index]
        return hermite((time - times[index]) / length, from: values[index], slope: slopes[index] * length,
                       to: values[next], slope: slopes[next] * length)
    }
}

/// The cubic from one value to another with a slope at each end, `part` of the way along. The slopes
/// are for the whole length.
func hermite(_ part: Double, from: Double, slope leaving: Double, to: Double, slope arriving: Double) -> Double {
    let square = part * part, cube = square * part
    return from * (2 * cube - 3 * square + 1) + leaving * (cube - 2 * square + part)
        + to * (3 * square - 2 * cube) + arriving * (cube - square)
}
