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

        /// When each beat falls, in seconds from the comment's start.
        var times: Times { Times(self) }
    }

    /// A comment's beats, in seconds from its start.
    struct Times: Sendable {
        /// The chord goes down, with the pointer on its spot.
        let keys: TimeInterval
        /// The button goes down.
        let click: TimeInterval
        /// The pin is placed and its field opens: at the click, or once a drag has ended.
        let open: TimeInterval
        /// The chord comes up, with the field open.
        let release: TimeInterval
        let typing: TimeInterval
        let typed: TimeInterval
        /// Return.
        let send: TimeInterval
        /// The request is stored and the card starts to slide into the corner.
        let card: TimeInterval
        /// The pin's copy leaves the window for the card's corner, once the pin's thinking light has faded.
        let takeOff: TimeInterval
        /// The pin is still on the card, and the thinking light starts there.
        let lands: TimeInterval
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
            keys = 0.72
            click = 1.05
            open = comment.place.isArea ? click + InkDemoScript.dragging : click
            release = open + 0.35
            typing = open + 0.55
            typed = typing + InkDemoScript.perCharacter * Double(comment.words.count)
            send = typed + 1.1
            card = send + InkDemoScript.storing
            takeOff = card + LiveMarksLayer.thinkingFade
            lands = takeOff + InkDemoScript.flying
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
        Comment(place: sketchArea, words: "draw this out of stars", changing: 2.6),
        Comment(place: .point(tailPin), words: "make this tail bigger", changing: 1.6),
        Comment(place: .point(wavesPin), words: "add waves down here", changing: 2.2),
    ]

    /// Where the pointer waits between comments, high on the page's right, clear of the fields and the waves.
    static let rest = CGPoint(x: 1040, y: 380)
    /// The sketch before the first comment.
    static let intro: TimeInterval = 1.5
    /// After the last comment the finished drawing holds this long, about 2 s from the last card leaving.
    static let held: TimeInterval = 1.7
    /// Then it dithers back to the sketch over this.
    static let dissolve: TimeInterval = 1.3
    static let finale: TimeInterval = held + dissolve + 0.5
    /// The waves end here, in desktop points, left of the card at rest in the corner at the default card settings,
    /// so the card never covers them.
    static let wavesEnd: CGFloat = 840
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
    static let dragging: TimeInterval = 0.62
    static let perCharacter: TimeInterval = 0.05
    /// The page's picture steps this many times a second, evenly. The pointer and live ink's parts move
    /// at the display's rate.
    static let pictureRate: Double = 12

    /// When each comment starts, from the loop's start.
    static let starts: [TimeInterval] = {
        var start = intro
        return comments.map { comment in
            defer { start += comment.times.end }
            return start
        }
    }()
    static let finaleStart = (starts.last ?? intro) + (comments.last?.times.end ?? 0)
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

        var times: Times? { comment.map { comments[$0].times } }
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
            let times = comments[index].times
            return clamp((since - times.change) / times.changing)
        }
        return Moment(comment: index, time: since, progress: progress, sinceFinale: loop >= finaleStart ? loop - finaleStart : nil, loop: loop)
    }

    /// The time the page's picture shows at `time`: the start of its twelfth of a second.
    static func pictureTime(_ time: TimeInterval) -> TimeInterval {
        (time * pictureRate + 1e-6).rounded(.down) / pictureRate
    }

    /// The pointer's tip: it reaches from the rest to the comment's spot, waits, drags for an area,
    /// holds through Return and the pin's flight to the card, and goes back.
    static func pointer(_ moment: Moment) -> CGPoint {
        guard moment.isLive, let index = moment.comment, let times = moment.times else { return rest }
        let place = comments[index].place, u = moment.time
        if u < 1 { return reach(from: rest, to: place.start, progress: u, bow: 0.1) }
        if case .area(let from, let to) = place, u < times.open {
            guard u >= times.click else { return from }
            let m = minJerk((u - times.click) / (times.open - times.click))
            return CGPoint(x: lerp(from.x, to.x, m), y: lerp(from.y, to.y, m))
        }
        if u < times.lands { return place.end }
        return reach(from: place.end, to: rest, progress: (u - times.lands) / 0.9, bow: 0.08)
    }

    /// The chord is down: from the pointer reaching its spot until the field has opened.
    static func chordDown(_ moment: Moment) -> Bool {
        guard moment.isLive, let times = moment.times else { return false }
        return moment.time >= times.keys && moment.time < times.release
    }

    static func returnDown(_ moment: Moment) -> Bool {
        guard moment.isLive, let times = moment.times else { return false }
        return moment.time >= times.send - 0.12 && moment.time < times.send + 0.02
    }

    /// How many of the comment's characters are typed.
    static func typed(_ moment: Moment) -> Int {
        guard moment.isLive, let index = moment.comment, let times = moment.times, moment.time >= times.typing else { return 0 }
        return min(comments[index].words.count, Int((moment.time - times.typing) / perCharacter) + 1)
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

    /// A hand's reach from `a` to `b`, bowed to one side.
    static func reach(from a: CGPoint, to b: CGPoint, progress: Double, bow: Double) -> CGPoint {
        let m = minJerk(progress), dx = b.x - a.x, dy = b.y - a.y, off = sin(.pi * m) * bow
        return CGPoint(x: a.x + dx * m - dy * off, y: a.y + dy * m + dx * off)
    }
}
