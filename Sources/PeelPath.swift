import Foundation
import simd

/// One card's peel and its sheet's exit, worked out whole when the card is deleted. Time runs from 0,
/// flat in the slot, to `peel`, when the last corner lets go, to `total`, when the sheet and its
/// shadow are past the screen's right edge. Playing it backwards is Undo. The numbers are in seconds,
/// points and degrees; `UITweaks.peelDuration` plays them faster or slower.
struct PeelPath {
    /// How long the peel takes before each sheet's own small variation.
    static let peelSeconds = 0.345
    /// The seconds between two steps of the exit.
    static let step = 1.0 / 240
    /// The part of the card that is unstuck at the end of the peel. A little over 1, so the last corner is clear.
    static let most = 1.01

    /// How much of the card is unstuck: a corner lifts, holds, and the rest follows.
    private static let unstuck = PeelCurve([(0, 0), (0.045, 0.11), (0.075, 0.155), (0.155, 0.166), (0.215, 0.37), (0.285, 0.74), (0.345, most)])
    private static let radius = PeelCurve([(0, 26), (0.075, 13), (0.155, 13), (0.23, 23), (0.345, 38)])
    private static let flap = PeelCurve([(0, 1 / 90), (0.155, 1 / 90), (0.345, 1 / 105)])
    private static let heading = PeelCurve([(0, 220), (0.155, 217), (0.23, 204), (0.345, 189)])
    /// How far the curl turns over before the free flap, in radians.
    private static let curlTurn = 2.3

    let size: CGSize
    private let corner: Double
    private let pace: Double
    private let headingOffset: Double
    private let phase: Double
    private let fan: Double
    /// From the card's centre to the screen's right edge.
    private let roomRight: Double
    let peel: Double
    private(set) var total = 0.0
    private var exit: [SheetPose] = []
    /// The sheet as its last corner lets go.
    let release: SheetShape

    /// `chance` is three numbers from 0 to 1 that make each sheet a little different from the last.
    init(size: CGSize, corner: CGFloat, roomRight: CGFloat, chance: SIMD3<Double>) {
        self.size = size
        self.corner = min(Double(corner), Double(min(size.width, size.height)) / 2)
        self.roomRight = Double(roomRight)
        pace = 0.95 + 0.11 * chance.z
        headingOffset = (chance.y - 0.5) * 9
        phase = (chance.x - 0.5) * 2.6
        fan = (chance.x - 0.5) * 120
        peel = Self.peelSeconds * pace
        release = Self.peeling(at: Self.peelSeconds, size: size, corner: self.corner, headingOffset: headingOffset)
        let before = Self.peeling(at: Self.peelSeconds - Self.step / pace, size: size, corner: self.corner, headingOffset: headingOffset)
        var speed = (release.pose - before.pose) * (1 / Self.step)
        speed.curl.x = 0
        speed.tilt = SIMD3(repeating: 0)
        fly(from: release.pose, speed: speed, x: 0)
    }

    /// The numbers for the `count`th sheet since launch.
    static func chance(_ count: Int) -> SIMD3<Double> {
        let turn = SIMD3(0.618, 0.414, 0.732) * Double(count) + 0.35
        return turn - floor(turn)
    }

    private static func peeling(at time: Double, size: CGSize, corner: Double, headingOffset: Double) -> SheetShape {
        let angle = (heading(time) + headingOffset) * .pi / 180, line = SIMD2(cos(angle), sin(angle))
        let across = abs(line.x) * (Double(size.width) / 2 - corner), down = abs(line.y) * (Double(size.height) / 2 - corner)
        let reach = across + down + corner
        let start = reach - unstuck(time) * 2 * reach, radius = radius(time)
        return SheetShape(stuckAlong: line, curlStart: start, curlEnd: start + radius * curlTurn, curl: SIMD3(0, 1 / radius, flap(time)))
    }

    /// How much of the card is unstuck at `time`, up to `most`.
    func loose(at time: Double) -> Double { Self.unstuck(min(max(time, 0), peel) / pace) }

    /// When `part` of the card is unstuck.
    func time(loose part: Double) -> Double {
        if part <= 0 { return 0 }
        if part >= Self.most { return peel }
        var early = 0.0, late = peel
        for _ in 0..<26 {
            let middle = (early + late) / 2
            if loose(at: middle) < part { early = middle } else { late = middle }
        }
        return (early + late) / 2
    }

    func shape(at time: Double) -> SheetShape {
        guard time >= peel else { return Self.peeling(at: max(0, time) / pace, size: size, corner: corner, headingOffset: headingOffset) }
        let steps = min((time - peel) / Self.step, Double(exit.count - 1)), index = min(Int(steps), exit.count - 2)
        return airborne(exit[index] + (exit[index + 1] - exit[index]) * (steps - Double(index)))
    }

    /// A sheet that is wholly off the card, in `pose`.
    func airborne(_ pose: SheetPose) -> SheetShape {
        SheetShape(line: release.line, curlStart: release.curlStart, curlEnd: release.curlEnd, pose: pose)
    }

    /// Works out the exit again, from any pose and speed. `x` is how far the sheet's slot has moved right since.
    mutating func fly(from pose: SheetPose, speed start: SheetPose, x: Double) {
        var pose = pose, speed = start
        let half = SIMD2(Double(size.width), Double(size.height)) / 2
        let ends: [SIMD2<Double>] = [-half, SIMD2(half.x, -half.y), half, SIMD2(-half.x, half.y), .zero]
        let step = Self.step
        exit = [pose]
        // Five seconds is far more than any sheet needs; it only bounds the loop.
        for count in 1..<1200 {
            let time = Double(count) * step
            let wind = SIMD2(2400 + 120 * sin(7 * time + phase), fan - 40)
            speed.place.x += 7 * (wind.x - speed.place.x) * step
            speed.place.y += 7 * (wind.y - speed.place.y) * step
            speed.place.z += (16 * (70 - pose.place.z) - 6.5 * speed.place.z) * step
            speed.place.w += (49 * (3.3 - pose.place.w) - 11.2 * speed.place.w) * step
            let curl = SIMD3(repeating: 1 / 62 + 0.0016 * sin(9 * time + phase))
            speed.curl += (225 * (curl - pose.curl) - 12.6 * speed.curl) * step
            let settling = min(time / 0.55, 1), settled = settling * settling * (3 - 2 * settling)
            let tilt = SIMD3(0.10 * sin(8 * time + phase), 0.16 * sin(7 * time + phase + 0.8), 0.10 * sin(6 * time + phase - 0.9))
            speed.tilt += (90 * (tilt * settled - pose.tilt) - 15 * speed.tilt) * step
            pose = pose + speed * step
            exit.append(pose)
            let gone = airborne(pose).place(ends).allSatisfy { x + $0.x - 3 * (3.9 + 0.17 * max(0, $0.z)) > roomRight }
            if gone { break }
        }
        total = peel + Double(exit.count - 1) * step
    }
}

/// The way back to the slot, from wherever the sheet is: one arc to where the last corner let go, then
/// the peel run backwards, slowing all the way down. Times are the way back's own, from 0 to `length`.
struct PeelReturn {
    /// How long pressing a whole sheet down takes. `UITweaks.peelUndoDuration` plays it faster or slower.
    static let pressSeconds = 0.28
    static let glideSeconds = 0.10

    private let glide: Double
    private let press: Double
    private let down: PeelCurve
    private let start: SheetPose
    private let speed: SheetPose
    private let arriving: SheetPose
    private let release: SheetPose
    var length: Double { glide + press }

    /// From the air, at `pose` and `speed`.
    init(_ path: PeelPath, from pose: SheetPose, speed: SheetPose) {
        press = Self.pressSeconds
        let slope = -1.2 * PeelPath.most / press
        down = PeelCurve([(0, PeelPath.most), (press, 0)], startSlope: slope, endSlope: 0)
        let release = path.release.pose, near = path.shape(at: path.time(loose: PeelPath.most - 0.01)).pose
        let away = simd_length(SIMD2(pose.place.x - release.place.x, pose.place.y - release.place.y))
        glide = Self.glideSeconds * min(max(sqrt(away / 380), 0.4), 1)
        start = pose
        self.speed = speed
        self.release = release
        arriving = (release - near) * (slope / 0.01)
    }

    /// From partway through the peel, with `part` of the card unstuck and `rate` more of it each second.
    init(_ path: PeelPath, loose part: Double, rate: Double) {
        press = max(0.12, Self.pressSeconds * sqrt(part / PeelPath.most))
        glide = 0
        // The sheet keeps its speed as it turns round, up to the most that does not peel it past its last corner.
        let most = max(0, PeelPath.most - part) * 6.75 / press
        down = PeelCurve([(0, part), (press, 0)], startSlope: min(max(rate, 0), most), endSlope: 0)
        start = path.release.pose
        speed = SheetPose()
        arriving = SheetPose()
        release = path.release.pose
    }

    /// The moment of the peel the sheet is back at, or nil while it is still in the air.
    func peelTime(at time: Double, on path: PeelPath) -> Double? {
        guard time >= glide else { return nil }
        return path.time(loose: min(max(down(time - glide), 0), PeelPath.most))
    }

    func shape(at time: Double, on path: PeelPath) -> SheetShape {
        if let peeling = peelTime(at: time, on: path) { return path.shape(at: peeling) }
        let part = max(0, time) / glide
        let square = part * part, cube = square * part
        let pose = start * (2 * cube - 3 * square + 1) + speed * (glide * (cube - 2 * square + part))
            + release * (3 * square - 2 * cube) + arriving * (glide * (cube - square))
        return path.airborne(pose)
    }
}
