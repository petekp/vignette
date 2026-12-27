import CoreGraphics
import Foundation

/// The Live Ink demo's story, in desktop points (`InkDemoDesktop.size`) and seconds: three comments on
/// a rough sketch of a whale, a few stars joined by straight lines, drawn as the first Macintosh drew.
/// A drag with the chord held draws an area round the sketch and asks to draw it out of stars, a click
/// on its small tail asks for a bigger one, and a click on the empty sky under it asks for waves. Each
/// answer changes the drawing. Nothing here draws.
enum InkDemoScript {
    /// Where a comment is made: a click's point, or a drag's two ends.
    enum Place: Equatable, Sendable {
        case point(CGPoint)
        case area(from: CGPoint, to: CGPoint)

        /// Where the press starts.
        var start: CGPoint {
            switch self {
            case .point(let point): point
            case .area(let from, _): from
            }
        }

        /// Where the press ends.
        var end: CGPoint {
            switch self {
            case .point(let point): point
            case .area(_, let to): to
            }
        }

        var isArea: Bool { if case .area = self { true } else { false } }
    }

    /// One comment: where it is made, what it says, and how long the drawing takes to change.
    struct Comment: Sendable {
        let place: Place
        let words: String
        let changing: TimeInterval
        /// How wide the spot the pointer aims for is, in desktop points. It sets how long the reach takes and
        /// how far it lands off the spot before its correction.
        let target: Double
        /// Seeds the hand's variations for this comment, so each loop plays them the same.
        let seed: UInt64

        /// When each beat falls, in seconds from the comment's start.
        var times: Times { Times(self) }
    }

    /// A comment's beats, in seconds from its start.
    struct Times: Sendable {
        /// The pointer reaches its spot.
        let arrive: TimeInterval
        /// The chord's first key goes down, with the pointer on its spot.
        let keys: TimeInterval
        /// The button goes down.
        let click: TimeInterval
        /// The pin is placed and its field opens: at the click, or once a drag has ended.
        let open: TimeInterval
        /// The chord's last key comes up, with the field open.
        let release: TimeInterval
        let typing: TimeInterval
        /// When each character's key goes down.
        let strokes: [TimeInterval]
        let typed: TimeInterval
        /// Return.
        let send: TimeInterval
        /// The request is stored and the card starts to slide into the corner.
        let card: TimeInterval
        /// The pin's copy leaves the window for the card's corner, once the pin's thinking light has faded.
        let takeOff: TimeInterval
        /// The pin is still on the card, and the thinking light starts there.
        let lands: TimeInterval
        /// The pointer leaves its spot for the rest.
        let leave: TimeInterval
        /// The session's answer starts to change the drawing.
        let change: TimeInterval
        let changing: TimeInterval
        /// The session's turn ends, and the pin on the card folds back.
        let done: TimeInterval
        /// The card slides out of the corner.
        let cardLeaves: TimeInterval
        /// The next comment starts.
        let end: TimeInterval

        init(_ comment: Comment) {
            arrive = Reach(from: InkDemoScript.rest, to: comment.place.start, target: comment.target, seed: comment.seed).length
            keys = arrive + 0.06
            click = arrive + InkDemoScript.restBeforePress
            open = comment.place.isArea ? click + InkDemoScript.dragging : click
            release = open + 0.35
            let typing = open + 0.55
            self.typing = typing
            strokes = InkDemoScript.keystrokes(comment.words, seed: comment.seed).map { typing + $0 }
            typed = strokes.last ?? typing
            send = typed + InkDemoScript.beforeReturn
            card = send + InkDemoScript.storing
            takeOff = card + LiveMarksLayer.thinkingFade
            lands = takeOff + InkDemoScript.flying
            leave = lands + InkDemoScript.linger
            change = lands + InkDemoScript.reading
            changing = comment.changing
            done = change + comment.changing + InkDemoScript.turnEnds
            cardLeaves = done + CommentFinish.foldBack.length(bloom: InkDemoScript.bloom, still: false) + InkDemoScript.cardStays
            end = cardLeaves + InkDemoScript.cardGoes
        }
    }

    /// Drawn from its bottom right corner to its top left, so its pin is at the top left and its field
    /// has room above the sketch.
    static let sketchArea = Place.area(from: CGPoint(x: 618, y: 632), to: CGPoint(x: 88, y: 340))
    /// On the small tail, near enough the page's left that its field fits right of it, clear of the whale.
    static let tailPin = CGPoint(x: 588, y: 584)
    /// The waves roll out from this pin's column, under the tail, so its field fits right of it and its done light clears the flukes.
    static let wavesPin = CGPoint(x: 582, y: 730)

    static let comments = [
        Comment(place: sketchArea, words: "draw this out of stars", changing: 2.6, target: 36, seed: 0x5EED_0001),
        Comment(place: .point(tailPin), words: "make this tail bigger", changing: 1.6, target: 22, seed: 0x5EED_0002),
        Comment(place: .point(wavesPin), words: "add waves down here", changing: 2.2, target: 90, seed: 0x5EED_0003),
    ]
    /// Each comment's beats, worked out once.
    static let times = comments.map(\.times)

    /// Where the pointer waits between comments, high on the page's right, clear of the fields and the waves.
    static let rest = CGPoint(x: 1040, y: 380)
    /// The sketch before the first comment.
    static let intro: TimeInterval = 1.5
    /// After the last comment the finished drawing holds this long, about 2 s from the last card leaving.
    static let held: TimeInterval = 1.7
    /// Then it dithers back to the sketch over this.
    static let dissolve: TimeInterval = 1.3
    static let finale: TimeInterval = held + dissolve + 0.5
    /// From Return until the request is stored and the card comes: the card's file and the window's picture are made.
    static let storing: TimeInterval = 0.1
    /// How long a pin's flight to the card takes, until it is still there (`SentPinsFlight.length`). A real card's
    /// thinking light starts then.
    static let flying: TimeInterval = 0.92
    /// From the pin landing on the card until the drawing starts to change, where a real send waits out its grace and
    /// the session reads the comment.
    static let reading: TimeInterval = 0.4
    /// From the drawing's last change until the session's turn ends.
    static let turnEnds: TimeInterval = 0.3
    /// From the pin's fold until the card leaves, and from then until the next comment.
    static let cardStays: TimeInterval = 0.3
    static let cardGoes: TimeInterval = 0.5
    /// How long a pin takes to bloom, and so to fold back, at the default settings.
    static let bloom = UITweaks().pinBloomDuration
    /// From the button going down until it comes up at the drag's end: a beat held still, the drag, and a beat still at its end.
    static let pressBeat: TimeInterval = 0.12
    static let dragMove: TimeInterval = 0.8
    static let releaseBeat: TimeInterval = 0.16
    static let dragging: TimeInterval = pressBeat + dragMove + releaseBeat
    /// The pointer rests on its spot this long before the button goes down.
    static let restBeforePress: TimeInterval = 0.28
    /// From the last character until Return goes down.
    static let beforeReturn: TimeInterval = 0.62
    /// The pointer stays this long after the pin lands on the card before it goes back to the rest.
    static let linger: TimeInterval = 0.3
    /// How wide the rest is as a target: anywhere in the page's empty right will do.
    static let restTarget: Double = 160
    /// The page's picture steps this many times a second, evenly. The pointer and live ink's parts move
    /// at the display's rate.
    static let pictureRate: Double = 12

    /// When each comment starts, from the loop's start.
    static let starts: [TimeInterval] = {
        var start = intro
        return Self.times.map { beats in
            defer { start += beats.end }
            return start
        }
    }()
    static let finaleStart = (starts.last ?? intro) + (Self.times.last?.end ?? 0)
    /// A whole number of the picture's steps, so the loop's last step is as long as the others.
    static let length = ((finaleStart + finale) * pictureRate).rounded(.up) / pictureRate

    /// The story at one time.
    struct Moment: Equatable, Sendable {
        /// The comment under way, or nil before the first.
        let comment: Int?
        /// Seconds since that comment started, or since the loop started before the first.
        let time: TimeInterval
        /// How far each comment's change has got, 0 to 1.
        let progress: [Double]
        /// Seconds since the finale started, or nil before it.
        let sinceFinale: TimeInterval?
        /// Loop time.
        let loop: TimeInterval

        var times: Times? { comment.map { InkDemoScript.times[$0] } }
        /// The comment's beats are under way: not the intro and not the finale.
        var isLive: Bool { comment != nil && sinceFinale == nil }
        /// How far the drawing has dithered back to the sketch.
        var dissolving: Double { sinceFinale.map { smooth(held, held + dissolve, $0) } ?? 0 }
    }

    static func moment(at time: TimeInterval) -> Moment {
        let loop = (time.truncatingRemainder(dividingBy: length) + length).truncatingRemainder(dividingBy: length)
        let index = starts.lastIndex { loop >= $0 }
        let since = index.map { loop - starts[$0] } ?? loop
        let progress = comments.indices.map { other -> Double in
            guard let index else { return 0 }
            if other < index { return 1 }
            if other > index { return 0 }
            let beats = Self.times[index]
            return clamp((since - beats.change) / beats.changing)
        }
        return Moment(comment: index, time: since, progress: progress, sinceFinale: loop >= finaleStart ? loop - finaleStart : nil, loop: loop)
    }

    /// The time the page's picture shows at `time`: the start of its twelfth of a second.
    static func pictureTime(_ time: TimeInterval) -> TimeInterval {
        (time * pictureRate + 1e-6).rounded(.down) / pictureRate
    }

    /// The pointer's tip: it reaches from the rest to the comment's spot, rests, drags for an area, holds through
    /// Return and the pin's flight to the card, lingers, and goes back.
    static func pointer(_ moment: Moment) -> CGPoint {
        guard moment.isLive, let index = moment.comment, let times = moment.times else { return rest }
        let comment = comments[index], place = comment.place, u = moment.time
        if u < times.arrive { return Reach(from: rest, to: place.start, target: comment.target, seed: comment.seed).point(at: u) }
        if case .area(let from, let to) = place, u < times.open {
            let moving = times.click + pressBeat
            guard u >= moving else { return from }
            return drag(from: from, to: to, progress: (u - moving) / dragMove, seed: comment.seed)
        }
        if u < times.leave { return place.end }
        return Reach(from: place.end, to: rest, target: restTarget, seed: comment.seed &+ 7).point(at: u - times.leave)
    }

    /// Which of a chord of `count` keys are down. The fingers land one after another from `keys` and lift one
    /// after another until `release`, never two in the same frame.
    static func chordKeys(_ moment: Moment, count: Int) -> [Bool] {
        guard moment.isLive, let index = moment.comment, let times = moment.times else { return Array(repeating: false, count: count) }
        var random = Random(seed: comments[index].seed &+ 3)
        var down = times.keys
        let downs = (0..<count).map { key -> TimeInterval in
            if key > 0 { down += 0.045 + 0.04 * random.next() }
            return down
        }
        let order = (0..<count).shuffled(using: &random)
        let gap = 0.03 + 0.02 * random.next()
        return (0..<count).map { key in
            let up = times.release - gap * Double(order.firstIndex(of: key) ?? 0)
            return moment.time >= downs[key] && moment.time < up
        }
    }

    /// Any key of the chord is down: from the first landing until the last lifts.
    static func chordDown(_ moment: Moment) -> Bool {
        guard moment.isLive, let times = moment.times else { return false }
        return moment.time >= times.keys && moment.time < times.release
    }

    static func returnDown(_ moment: Moment) -> Bool {
        guard moment.isLive, let times = moment.times else { return false }
        return moment.time >= times.send - 0.1 && moment.time < times.send + 0.04
    }

    /// How many of the comment's characters are typed.
    static func typed(_ moment: Moment) -> Int {
        guard moment.isLive, let times = moment.times else { return 0 }
        return times.strokes.prefix { $0 <= moment.time }.count
    }

    // MARK: The hand

    /// When each of `words`' characters is typed, in seconds from the first. The gaps follow published typing
    /// rhythm (Dhakal et al., "Observations on Typing from 136 Million Keystrokes", CHI 2018): letters typed by
    /// different hands come faster than a letter repeated, gaps round a space are longer, common words go
    /// faster, and some words start after a pause. There are no typos.
    static func keystrokes(_ words: String, seed: UInt64) -> [TimeInterval] {
        let left = Set("qwertasdfgzxcvb"), common: Set<Substring> = ["this", "the", "of", "out", "make", "add", "down", "here"]
        var random = Random(seed: seed)
        var time = 0.0, previous: Character?, strokes: [TimeInterval] = []
        var word = Substring("")
        let characters = Array(words)
        for (index, character) in characters.enumerated() {
            if character != " ", previous == nil || previous == " " {
                word = Substring(String(characters[index...]).split(separator: " ").first ?? "")
            }
            if let previous {
                var gap = 0.068
                if character == " " || previous == " " { gap *= 1.2 }
                else if character == previous { gap *= 1.3 }
                else if left.contains(character) != left.contains(previous) { gap *= 0.82 }
                if character != " ", previous != " ", common.contains(word) { gap *= 0.85 }
                gap *= exp(0.18 * random.normal())
                if previous == " ", random.next() < 0.35 { gap += 0.12 + 0.16 * random.next() }
                time += gap
            }
            strokes.append(time)
            previous = character
        }
        return strokes
    }

    /// A hand's reach from `from` to a spot `target` points wide at `to`. It takes as long as Fitts's law gives
    /// for the distance and width. Its first movement starts quickly, slows for longer, bows a little to one side
    /// and lands just short of the spot or, now and then, just past it. A short second movement corrects onto the spot,
    /// as a person's aimed reaches do (minimum-jerk submovements).
    struct Reach {
        let from: CGPoint
        let to: CGPoint
        /// Where the first movement lands.
        let aim: CGPoint
        let bow: Double
        let length: TimeInterval
        /// The first movement's share of the reach.
        let primary: Double

        init(from: CGPoint, to: CGPoint, target: Double, seed: UInt64) {
            var random = Random(seed: seed)
            let dx = to.x - from.x, dy = to.y - from.y, distance = max(1, hypot(dx, dy))
            self.from = from
            self.to = to
            length = 0.22 + 0.13 * log2(distance / target + 1)
            bow = (random.next() < 0.5 ? -1 : 1) * (0.04 + 0.06 * random.next())
            let overshoots = random.next() < 0.3
            let miss = min(0.45 * target, 0.04 * distance, 14) * (0.5 + 0.5 * random.next()) * (overshoots ? 1 : -1)
            let aside = min(0.2 * target, 6) * (random.next() * 2 - 1)
            aim = CGPoint(x: to.x + (dx * miss - dy * aside) / distance, y: to.y + (dy * miss + dx * aside) / distance)
            primary = 0.8
        }

        func point(at time: TimeInterval) -> CGPoint {
            let p = time / length
            guard p < 1 else { return to }
            if p < primary {
                let m = minJerk(1 - pow(1 - p / primary, 1.3)), dx = aim.x - from.x, dy = aim.y - from.y, off = sin(.pi * m) * bow
                return CGPoint(x: from.x + dx * m - dy * off, y: from.y + dy * m + dx * off)
            }
            let m = minJerk((p - primary) / (1 - primary))
            return CGPoint(x: lerp(aim.x, to.x, m), y: lerp(aim.y, to.y, m))
        }
    }

    /// The drag round an area: it gathers speed, eases in its middle, slows to a stop exactly at `to`, and bows a little.
    static func drag(from: CGPoint, to: CGPoint, progress: Double, seed: UInt64) -> CGPoint {
        var random = Random(seed: seed &+ 5)
        let bow = (random.next() < 0.5 ? -1 : 1) * (0.02 + 0.02 * random.next())
        let warped = minJerk(1 - pow(1 - clamp(progress), 1.2))
        let m = warped + 0.025 * sin(2 * .pi * warped)
        let dx = to.x - from.x, dy = to.y - from.y, off = sin(.pi * m) * bow
        return CGPoint(x: from.x + dx * m - dy * off, y: from.y + dy * m + dx * off)
    }

    /// A seeded generator, so every loop plays the same hand (SplitMix64).
    struct Random: RandomNumberGenerator {
        private var state: UInt64
        init(seed: UInt64) { state = seed }
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
        /// Uniform in 0 to 1.
        mutating func next() -> Double { Double(next() >> 11) / Double(1 << 53) }
        /// Standard normal.
        mutating func normal() -> Double {
            let u: Double = max(next(), 1e-12), v: Double = next()
            return sqrt(-2 * log(u)) * cos(2 * .pi * v)
        }
    }

    // MARK: Easing, as the mock's

    static func clamp(_ x: Double, _ low: Double = 0, _ high: Double = 1) -> Double { min(high, max(low, x)) }
    static func lerp(_ a: Double, _ b: Double, _ p: Double) -> Double { a + (b - a) * p }
    static func smooth(_ e0: Double, _ e1: Double, _ x: Double) -> Double {
        let u = clamp((x - e0) / (e1 - e0))
        return u * u * (3 - 2 * u)
    }
    static func ease(_ x: Double) -> Double {
        let x = clamp(x)
        return x < 0.5 ? 4 * x * x * x : 1 - pow(-2 * x + 2, 3) / 2
    }
    static func easeOut(_ x: Double) -> Double { 1 - pow(1 - clamp(x), 3) }
    /// Eases out past 1 and settles back, by `overshoot`.
    static func back(_ x: Double, overshoot: Double) -> Double {
        let x = clamp(x), c = overshoot + 1
        return 1 + c * pow(x - 1, 3) + overshoot * pow(x - 1, 2)
    }
    static func minJerk(_ x: Double) -> Double {
        let x = clamp(x)
        return x * x * x * (10 + x * (-15 + 6 * x))
    }
}
