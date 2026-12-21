import QuartzCore

/// The light that fills a pending mark while the pen is held still (`LiveInkHold`), drawn inside its
/// gel by `gelLight` (`InkGel.metal`): a thread of light along the gel's middle runs back from where the
/// pen lifted to where it landed, spreading to the gel's edge behind its round front, with a glow round
/// it. One front runs through all the pending ink, newest mark first, easing in and out; this is one
/// mark's part of it. With motion off the whole mark brightens evenly over the wait instead.
struct HoldFillBand: Equatable {
    /// How it looks, from the tweaks.
    struct Look: Equatable {
        /// 0 to 1: how bright its light is.
        var brightness: Double
        /// How strong its glow is.
        var glow: Double
        /// How soft its front is, in points either side of it.
        var softness: Double

        init(_ ui: UITweaks) {
            brightness = ui.liveInkHoldLight
            glow = ui.liveInkHoldGlow
            softness = ui.liveInkHoldFront
        }
    }

    /// When the front runs through all the pending ink, in media time.
    let begin: CFTimeInterval
    let end: CFTimeInterval
    /// This mark's part of that run, 0 to 1: the front is at its lift at the lower bound and reaches
    /// its start at the upper.
    let share: ClosedRange<Double>
    let even: Bool
    let look: Look
    /// It is fading out, and goes once it has.
    private(set) var leaving: Leaving?

    enum Leaving: Equatable {
        /// The pen went down again at `at`, `progress` through the wait: the light fades where it had reached.
        case takenBack(at: CFTimeInterval, progress: Double, fade: CFTimeInterval)
        /// The ink joined its note at `at`: the light runs on to the line's start over `finishing`, then
        /// swells once and fades over `fade`.
        case committed(at: CFTimeInterval, progress: Double, finishing: CFTimeInterval, fade: CFTimeInterval)
    }

    /// The light at a moment: how far its front has reached along the mark, 0 at the lift and 1 at the
    /// start; how much of it shows; its swell as the note opens, 0 to 1; and how far through the wait
    /// it is, 0 to 1, which an even fill brightens by.
    struct Light: Equatable {
        var reached: Double
        var amount: Double
        var swell: Double
        var progress: Double
    }

    var isLeaving: Bool { leaving != nil }

    /// The fills for `times`, each mark's fill from when it begins, in media time, for how long it runs:
    /// together they make one front through all of them.
    static func fills(_ times: [Mark.ID: (begin: CFTimeInterval, duration: CFTimeInterval)], look: Look, even: Bool) -> [Mark.ID: HoldFillBand] {
        guard let begin = times.values.map(\.begin).min(), let end = times.values.map({ $0.begin + $0.duration }).max() else { return [:] }
        let total = end - begin
        return times.mapValues { time in
            let lower = total > 0 ? (time.begin - begin) / total : 0
            let upper = total > 0 ? (time.begin + time.duration - begin) / total : 1
            return HoldFillBand(begin: begin, end: end, share: lower...max(lower, upper), even: even, look: look)
        }
    }

    /// The light at `now`, or nil once it has gone.
    func light(at now: CFTimeInterval) -> Light? {
        switch leaving {
        case nil:
            let progress = progress(at: now)
            return Light(reached: reached(Self.pace(progress)), amount: 1, swell: 0, progress: progress)
        case let .takenBack(at, progress, fade):
            let gone = fade > 0 ? (now - at) / fade : 1
            guard gone < 1 else { return nil }
            return Light(reached: reached(Self.pace(progress)), amount: 1 - max(gone, 0), swell: 0, progress: progress)
        case let .committed(at, progress, finishing, fade):
            let since = max(now - at, 0)
            if since < finishing {
                let run = since / finishing
                let pace = Self.pace(progress)
                return Light(reached: reached(pace + (1 - pace) * Self.inOut(run)), amount: 1, swell: 0,
                             progress: progress + (1 - progress) * run)
            }
            let after = since - finishing
            guard after < fade else { return nil }
            // An even fill only crossfades; one that ran swells once as the note opens, then fades.
            if even { return Light(reached: 1, amount: 1 - Self.inOut(after / fade), swell: 0, progress: finishing > 0 ? 1 : progress) }
            let held = fade / 3
            return Light(reached: 1, amount: after < held ? 1 : 1 - Self.inOut((after - held) / (fade - held)),
                         swell: sin(.pi * min(after / (fade * 0.75), 1)), progress: 1)
        }
    }

    /// The pen went down again: the light fades where it has reached, over `fade`.
    mutating func takeBack(at now: CFTimeInterval, fade: CFTimeInterval) {
        guard leaving == nil else { return }
        leaving = .takenBack(at: now, progress: progress(at: now), fade: fade)
    }

    /// The ink joined its note: the light runs on to the line's start over `finishing`, which is 0
    /// when it is there already, then fades over `fade`.
    mutating func commit(at now: CFTimeInterval, finishing: CFTimeInterval, fade: CFTimeInterval) {
        guard leaving == nil else { return }
        leaving = .committed(at: now, progress: progress(at: now), finishing: finishing, fade: fade)
    }

    /// How far through the wait `now` is, 0 to 1.
    private func progress(at now: CFTimeInterval) -> Double {
        end > begin ? min(max((now - begin) / (end - begin), 0), 1) : 1
    }

    /// How far this mark's front has reached once the front through all the ink is `pace` of the way.
    private func reached(_ pace: Double) -> Double {
        let width = share.upperBound - share.lowerBound
        guard width > 0 else { return pace >= share.upperBound ? 1 : 0 }
        return min(max((pace - share.lowerBound) / width, 0), 1)
    }

    /// The front's place through all the ink `progress` of the way through the wait: slow off the lift,
    /// quickest along the middle, slow into the start.
    private static func pace(_ progress: Double) -> Double { inOut(progress) }

    private static func inOut(_ x: Double) -> Double { 0.5 - 0.5 * cos(.pi * min(max(x, 0), 1)) }

    /// The shader's values for `fills` at `now` on a line `length` points long (`holdFill`, `holdLook` in
    /// `GelUniforms`): the newest two, the newest first. A front starts one softness past the lift, so
    /// its light rises out of the line's end, and ends one past the start, so the line is lit to its end.
    static func uniforms(_ fills: [HoldFillBand], at now: CFTimeInterval, length: CGFloat)
        -> (fill: (SIMD4<Float>, SIMD4<Float>), look: SIMD4<Float>) {
        guard let newest = fills.last else { return ((.zero, .zero), .zero) }
        let look = newest.look
        let soft = max(look.softness, 0.5), line = Double(length)
        let slots = fills.suffix(2).reversed().map { fill -> SIMD4<Float> in
            guard let light = fill.light(at: now) else { return .zero }
            let front = line + soft - light.reached * (line + 2 * soft)
            return SIMD4(Float(front), Float(light.amount), Float(light.swell), Float(light.progress))
        }
        return ((slots[0], slots.count > 1 ? slots[1] : .zero),
                SIMD4(Float(look.brightness), Float(look.glow), Float(soft), newest.even ? 1 : 0))
    }

    /// How far its glow shows past the line, in points: where its falloff in `gelLight` drops below one
    /// step of an 8-bit colour at its strongest.
    static func reach(_ ui: UITweaks) -> CGFloat {
        let strongest = 0.28 * ui.liveInkHoldLight * ui.liveInkHoldGlow
        guard strongest * 255 > 1 else { return 0 }
        return CGFloat(1.2 * ui.inkGelGlowRadius * sqrt(log(255 * strongest) / 3))
    }
}

extension LiveMarksLayer {
    /// Fills each of `times`' marks this layer draws: from when its fill begins, in media time, for
    /// how long it runs. A mark filling already starts again.
    func fillHeld(_ times: [Mark.ID: (begin: CFTimeInterval, duration: CFTimeInterval)], look: HoldFillBand.Look, even: Bool) {
        for (id, fill) in HoldFillBand.fills(times, look: look, even: even) { drawn[id]?.ink?.fillHeld(fill) }
    }

    /// The pen went down: every fill fades where it has reached.
    func takeBackHeldFills(fade: CFTimeInterval) {
        let now = CACurrentMediaTime()
        for record in drawn.values { record.ink?.takeBackHeldFill(at: now, fade: fade) }
    }

    /// The pending ink joined its note: every fill finishes, over `finishing`, and fades.
    func commitHeldFills(finishing: CFTimeInterval, fade: CFTimeInterval) {
        let now = CACurrentMediaTime()
        for record in drawn.values { record.ink?.commitHeldFill(at: now, finishing: finishing, fade: fade) }
    }
}
