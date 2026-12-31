import Foundation

/// The springs under the thumbnails as Shift is pressed (`docs/rules/stack.md`). Each has its own place and speed, and is
/// tied to the ones above and below it. A press adds speed to the lowest, and the ties carry it up the column, so a press
/// adds to whatever is still moving. What lands on a thumbnail adds speed to the same springs, and to two more that let it go
/// aside and turn. It reads no clock: `StackSqueeze` steps it once a frame.
struct StackPush {
    /// A thumbnail in the column, from the lowest up.
    struct Place {
        let id: UUID
        /// Counted up from the lowest one in view that can take a push.
        let number: Int
        let isNearView: Bool
        /// Its slot was there before, and held its picture.
        let wasThere: Bool
        /// 0 far from the pointer, 1 under it.
        let nearPointer: Double
    }

    struct Tuning {
        var depth: Double
        var speed: Double
        var variation: Double
    }

    private struct Spring {
        var x = 0.0, speed = 0.0

        func isStill(within least: Double) -> Bool { abs(x) < least && abs(speed) < 25 * least }
    }

    /// The speed a thumbnail takes from what lands on it: in points a second to the right and down, and in degrees a second clockwise.
    struct Knock: Equatable {
        var aside: Double
        var down: Double
        var turn: Double

        /// How far a thumbnail turns, as a share of what a loose plate would: something under its edges holds it.
        private static let turns = 0.3

        /// For something that comes in at `velocity` with `weight` times the thumbnail's weight, at `place` from the middle of a
        /// thumbnail of `size`, all with y down. One hit off its middle turns, as an even plate does.
        init(_ velocity: CGVector, weight: Double, at place: CGVector, on size: CGSize) {
            (aside, down) = (weight * velocity.dx, weight * velocity.dy)
            let inertia = (size.width * size.width + size.height * size.height) / 12
            turn = inertia > 0 ? Self.turns * (place.dx * down - place.dy * aside) / inertia * 180 / .pi : 0
        }
    }

    private struct Arrival {
        var at: Double
        var level: Double
    }

    private struct Thumbnail {
        let id: UUID
        var number: Int
        /// How far down it is, in points.
        var place = Spring()
        /// How far to the right it is, in points, and how far round, in degrees clockwise. Only what lands on it moves these.
        var aside = Spring(), turn = Spring()
        /// How hard it is pressed, which darkens and shrinks it.
        var press = Spring()
        var arrivals: [Arrival] = []
        var level = 0.0
        var levelSince = 0.0
        /// `level`, eased, so a press does not pull at once.
        var held = 0.0
        /// How near the pointer is. One about to be clicked moves less.
        var calm = 0.0
        let weight = 1 + 0.05 * Double.random(in: -1...1)
        let phase = 0.6 * Double.random(in: -1...1)
    }

    private static let longestStep = 1.0 / 960
    /// After a longer stall the springs carry on from here, and do not run for minutes to catch up.
    private static let longestStall = 1.0
    private static let kick = 150.0, climb = 24.0, frequency = 3.3, damping = 0.34

    private var thumbnails: [Thumbnail] = []
    private var clock = 0.0
    private(set) var isDown = false
    private var pressedAt = -9.0
    /// How much has been pressed lately, 0 to 1.
    private var energy = 0.0
    private var strength = 1.0, pace = 1.0, tone = 1.0
    private var lean = 1.0, leanNow = 1.0
    /// Less while a capital is typed.
    private var capital = 1.0
    private var hush = 0.0
    /// How much the held thumbnails drift.
    private var life = 0.0
    private var depth = 1.0
    private var moves = true

    private(set) var isAtRest = true

    // MARK: Keys

    /// `letters` is how many keys were pressed just before: a capital in a run of them pushes less.
    mutating func press(isRight: Bool, letters: Double, _ tuning: Tuning) {
        let gap = clock - pressedAt, isQuick = gap < 0.35, vary = tuning.variation * 2
        func some(_ part: Double) -> Double { 1 + part * vary * .random(in: -1...1) }
        isDown = true
        isAtRest = false
        pressedAt = clock
        depth = tuning.depth
        energy = min(1, energy + (gap < 0.8 ? 0.34 : 0.12))
        strength = (isRight ? 1 : 0.76) * (1 - 0.55 * min(1, letters / 5)) * (1 - 0.2 * energy) * some(0.14)
        capital = 1
        pace = (1 + 0.5 * energy) * some(0.12)
        tone = some(0.08)
        lean = (isRight ? 1 : -1) * (isQuick ? -0.7 : 1) * some(0.4)
        var at = clock, arrivals = [at]
        for _ in 0..<top { at += some(0.35) / climb(tuning); arrivals.append(at) }
        for index in thumbnails.indices { arrive(index, at: arrivals[thumbnails[index].number], level: strength) }
        kick(strength * (1 + 0.3 * energy) * (isQuick ? 1.25 : 1))
    }

    mutating func release(_ tuning: Tuning) {
        guard isDown else { return }
        isDown = false
        let isStillClimbing = thumbnails.contains { $0.number == top && $0.arrivals.contains { $0.level > 0 } }
        for index in thumbnails.indices {
            let number = thumbnails[index].number
            guard isStillClimbing else {
                // After a hold they come up from the top down.
                let step = min(1 / (climb(tuning) * 1.5), 0.36 / Double(top + 1))
                arrive(index, at: clock + Double(top - number) * step, level: 0)
                continue
            }
            // A tap's release follows it up, and the tap fades on the way.
            var at = thumbnails[index].levelSince
            if let last = thumbnails[index].arrivals.lastIndex(where: { $0.level > 0 }) {
                thumbnails[index].arrivals[last].level *= exp(-Double(number) / 7)
                at = thumbnails[index].arrivals[last].at
            }
            arrive(index, at: at + clock - pressedAt, level: 0)
        }
        kick(-0.4 * strength)
    }

    /// A key pressed with Shift down: a capital, which quiets the push.
    mutating func letter() {
        guard isDown else { return }
        capital = 0.45
        hush = 1
        kick(0.05)
    }

    // MARK: Landings

    mutating func land(on id: UUID, _ knock: Knock) {
        guard let index = thumbnails.firstIndex(where: { $0.id == id }) else { return }
        isAtRest = false
        thumbnails[index].place.speed += knock.down
        thumbnails[index].aside.speed += knock.aside
        thumbnails[index].turn.speed += knock.turn
    }

    mutating func stop() {
        thumbnails = []
        isDown = false
        isAtRest = true
    }

    private var top: Int { thumbnails.last?.number ?? 0 }
    private func climb(_ tuning: Tuning) -> Double { Self.climb * tuning.speed * pace }

    private mutating func arrive(_ index: Int, at time: Double, level: Double) {
        let last = thumbnails[index].arrivals.last.map { $0.at + 0.012 } ?? 0
        thumbnails[index].arrivals.append(Arrival(at: max(time, last), level: level))
    }

    private mutating func kick(_ strength: Double) {
        for index in thumbnails.indices where thumbnails[index].number == 0 { thumbnails[index].place.speed += Self.kick * depth * strength }
    }

    // MARK: The column

    /// The column scrolled, narrowed, or gained or lost thumbnails. One that is moving stays while it has a slot. One
    /// that the view comes near is already down, out of sight, and one that takes its slot starts from rest.
    mutating func follow(_ places: [Place]) {
        let before = Dictionary(thumbnails.map { ($0.id, $0) }) { $1 }
        thumbnails = places.compactMap { place in
            if var thumbnail = before[place.id] {
                thumbnail.number = place.number
                return thumbnail
            }
            guard place.isNearView else { return nil }
            var thumbnail = Thumbnail(id: place.id, number: place.number)
            thumbnail.calm = place.nearPointer
            guard isDown else { return thumbnail }
            thumbnail.level = strength
            thumbnail.levelSince = pressedAt
            guard place.wasThere, clock > pressedAt else { return thumbnail }
            thumbnail.held = wanted(thumbnail)
            thumbnail.place.x = target(thumbnail)
            thumbnail.press.x = thumbnail.held
            return thumbnail
        }
    }

    // MARK: Time

    /// Time passed with everything at rest.
    mutating func rest(for seconds: Double) {
        clock += seconds
        energy *= exp(-seconds / 1.5)
        hush = 0
        life = 0
        leanNow = lean
    }

    /// Steps the springs `seconds` on. `unshaded` are drawn without a shade. With `moves` false they only darken.
    mutating func advance(by seconds: Double, _ tuning: Tuning, moves: Bool, nearPointer: (UUID) -> Double, unshaded: Set<UUID>) {
        let seconds = min(max(seconds, 0), Self.longestStall)
        guard seconds > 0 else { return }
        depth = tuning.depth
        self.moves = moves
        for index in thumbnails.indices {
            thumbnails[index].calm += (nearPointer(thumbnails[index].id) - thumbnails[index].calm) * (1 - exp(-seconds / 0.14))
        }
        let isShaded = thumbnails.map { !unshaded.contains($0.id) }
        // The same steps whatever the screen's rate, up to a rounding.
        let steps = Int((seconds / Self.longestStep - 1e-6).rounded(.up))
        for _ in 0..<steps { step(seconds / Double(steps), tuning, moves: moves, isShaded) }
        settle()
    }

    private mutating func step(_ dt: Double, _ tuning: Tuning, moves: Bool, _ isShaded: [Bool]) {
        clock += dt
        energy *= exp(-dt / 1.5)
        let isHeld = isDown && clock - pressedAt > 0.35
        life += ((isHeld ? 1 : 0) - life) * (1 - exp(-dt / (isHeld ? 0.9 : 0.25)))
        leanNow += (lean - leanNow) * (1 - exp(-dt / 0.05))
        hush *= exp(-dt / 0.15)
        let count = thumbnails.count, quiet = exp(-dt * 14 * hush)
        let tie = climb(tuning), rub = tie * 0.22, pull = tie * tie, turn = 2 * Double.pi * Self.frequency * (1 + 0.35 * energy) * tone
        var off: [Double] = []
        off.reserveCapacity(count)
        for index in 0..<count {
            while let next = thumbnails[index].arrivals.first, next.at <= clock {
                thumbnails[index].level = next.level
                thumbnails[index].levelSince = next.at
                thumbnails[index].arrivals.removeFirst()
            }
            let thumbnail = thumbnails[index]
            thumbnails[index].held += (wanted(thumbnail) - thumbnail.held) * (1 - exp(-dt / (0.03 + 0.006 * Double(thumbnail.number))))
            let pressed = !isShaded[index] ? 0 : moves ? thumbnails[index].held : isDown ? 1 : 0
            let shadeTurn = 2 * Double.pi * 5
            thumbnails[index].press.speed += (shadeTurn * shadeTurn * (pressed - thumbnail.press.x) - 2 * shadeTurn * thumbnail.press.speed) * dt
            thumbnails[index].press.x += thumbnails[index].press.speed * dt
            off.append(thumbnail.place.x - target(thumbnails[index]))
        }
        guard moves else {
            for index in 0..<count { (thumbnails[index].place, thumbnails[index].aside, thumbnails[index].turn) = (Spring(), Spring(), Spring()) }
            return
        }
        let speeds = thumbnails.map(\.place.speed)
        for index in 0..<count {
            let own = turn * thumbnails[index].weight
            var force = -own * own * off[index] - 2 * Self.damping * own * speeds[index]
            for other in [index - 1, index + 1] where other >= 0 && other < count {
                force += pull * (off[other] - off[index]) + rub * (speeds[other] - speeds[index])
            }
            thumbnails[index].place.speed = (speeds[index] + force * dt) * quiet
            thumbnails[index].place.x += thumbnails[index].place.speed * dt
            // Nothing beside a thumbnail ties it to the others.
            for spring in [\Thumbnail.aside, \.turn] {
                let now = thumbnails[index][keyPath: spring]
                thumbnails[index][keyPath: spring].speed += (-own * own * now.x - 2 * Self.damping * own * now.speed) * dt
                thumbnails[index][keyPath: spring].x += thumbnails[index][keyPath: spring].speed * dt
            }
        }
    }

    private func wanted(_ thumbnail: Thumbnail) -> Double {
        thumbnail.level * capital * (0.8 + 0.2 * (1 - exp(-(clock - thumbnail.levelSince) / 0.7)))
    }

    /// Its even step down, and a slow drift while Shift stays down.
    private func target(_ thumbnail: Thumbnail) -> Double {
        let number = Double(thumbnail.number), wave = 2 * Double.pi * 0.31
        let drift = 0.7 * sin(wave * clock - 0.75 * number + thumbnail.phase) + 0.3 * sin(wave * 1.62 * clock - 0.4 * number + 3 * thumbnail.phase)
        return depth * (thumbnail.held * Self.drop(thumbnail.number) + life * drift * 1.5)
    }

    /// Too small to see, so they stop.
    private mutating func settle() {
        isAtRest = !isDown && life < 0.005 && thumbnails.allSatisfy {
            $0.arrivals.isEmpty && $0.level == 0 && $0.held < 0.002 && $0.place.isStill(within: 0.02) && $0.aside.isStill(within: 0.02)
                && $0.turn.isStill(within: 0.01) && abs($0.press.x) < 0.002 && abs($0.press.speed) < 0.05
        }
        if isAtRest { thumbnails = [] }
    }

    // MARK: Drawing

    var poses: [UUID: SqueezePose] {
        var below: (number: Int, drop: Double)?
        return Dictionary(uniqueKeysWithValues: thumbnails.map { thumbnail in
            // The ones above a thumbnail near the pointer stay up with it, or they would lie over it.
            let drop = Self.drop(thumbnail.number), highest = below.map { $0.drop + Self.drop(thumbnail.number) - Self.drop($0.number) + 1 }
            let keep = min(1 - 0.6 * thumbnail.calm, (highest ?? drop) / drop)
            below = (thumbnail.number, drop * keep)
            return (thumbnail.id, SqueezePose(drop: thumbnail.place.x * keep, aside: thumbnail.aside.x * keep, press: moves ? thumbnail.press.x * depth * keep : 0,
                                              dark: 0.1 * min(depth, 1) * thumbnail.press.x,
                                              tilt: (thumbnail.turn.x - 0.9 * leanNow * tanh(thumbnail.place.speed / 240)) * keep))
        })
    }

    /// Even steps, so every gap closes by the same amount.
    private static func drop(_ number: Int) -> Double { 5 + 4.2 * Double(number) }
}
