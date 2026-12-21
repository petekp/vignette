import CoreGraphics
import Foundation

/// What the Live Ink tab's masthead plays, scene after scene without end: the pointer circles part of
/// one of two simulated apps, writes a note about it and sends it, then moves on to the other app,
/// where the next scene starts. Each scene changes how the part it circled looks, and the next time
/// round that part starts from the change. Pure, so a test can play it without a window.
///
/// Places are in the simulated desktop's points (`InkDemoDesktop.size`), y down. Times are seconds
/// from the scene's start.
@MainActor
enum InkDemoScript {
    enum App: Equatable {
        /// A web page in a browser, in light.
        case browser
        /// A native app's dashboard, in dark.
        case stats
    }

    /// The parts of the apps a scene circles, in the order the scenes take them.
    enum Part: Int, CaseIterable {
        case button, chart, headline, figure

        var app: App {
            switch self {
            case .button, .headline: .browser
            case .chart, .figure: .stats
            }
        }

        /// What the note asks, one each time round.
        var notes: [String] {
            switch self {
            case .button: ["make this pop more", "try other styles"]
            case .chart: ["show this as a trend", "other ways to show this?"]
            case .headline: ["shorter, punchier", "a few more takes"]
            case .figure: ["make this stand out", "less plain?"]
            }
        }
    }

    /// How many looks each part has. Each scene moves its part to another of them.
    static let looksPerPart = 4

    /// Which look each part has, by index, 0 being how the apps start.
    struct Looks: Equatable {
        private var indices = [Int](repeating: 0, count: Part.allCases.count)

        subscript(part: Part) -> Int {
            get { indices[part.rawValue] }
            set { indices[part.rawValue] = newValue }
        }
    }

    struct Scene: Equatable {
        let index: Int
        let part: Part
        let note: String
        /// The looks as the scene starts.
        let before: Looks
        /// The look the scene leaves its part in.
        let picked: Int

        var app: App { part.app }

        var after: Looks {
            var looks = before
            looks[part] = picked
            return looks
        }
    }

    /// Scene `index`, from 0. Each later scene starts from the looks the ones before it left.
    static func scene(_ index: Int) -> Scene {
        var looks = Looks()
        for earlier in 0..<max(index, 0) { looks = make(earlier, from: looks).after }
        return make(max(index, 0), from: looks)
    }

    static func part(ofScene index: Int) -> Part {
        Part.allCases[max(index, 0) % Part.allCases.count]
    }

    private static func make(_ index: Int, from looks: Looks) -> Scene {
        let part = part(ofScene: index)
        let round = index / Part.allCases.count
        let others = (0..<looksPerPart).filter { $0 != looks[part] }
        return Scene(index: index, part: part, note: part.notes[round % part.notes.count], before: looks,
                     picked: others[(round + index) % others.count])
    }

    // MARK: Beats

    enum Beat: Equatable {
        /// The hand holds the chord, or lets go.
        case chord(down: Bool)
        /// The pen lands and circles the scene's part, taking `circling`.
        case circle
        /// The pen lifts with the chord still held, and the hold before the note runs.
        case lift
        case openNote
        /// The note's words, as typed so far.
        case type(String)
        /// Return: the note is sent, and the ink thinks while the session works.
        case send
        /// The ink and the note leave.
        case leave
        /// The pointer moves on to the other app.
        case moveOn
        /// The session's change: the part takes its new look.
        case change
    }

    struct Step: Equatable {
        let at: TimeInterval
        let beat: Beat
    }

    static let sceneLength: TimeInterval = 11
    static let chordAt: TimeInterval = 1.0
    static let circleAt: TimeInterval = 1.15
    static let circling: TimeInterval = 1.0
    /// From the pen lifting to the note opening, with the chord held throughout: live ink's own wait.
    static let holding: TimeInterval = UITweaks().liveInkHoldSeconds
    static let typingStart: TimeInterval = 0.55
    static let perCharacter: TimeInterval = 0.05
    static let sendAfterTyping: TimeInterval = 0.4
    static let leaveAfterSend: TimeInterval = 0.5
    /// Longer than the ink and the note take to leave at full motion (`LiveMarksLayer.finishDuration`,
    /// `popoverLeave`), so the camera does not move under them.
    static let moveOnAfterLeave: TimeInterval = 0.7
    static let moving: TimeInterval = 0.8
    static let changeAt: TimeInterval = 9.6

    static var liftAt: TimeInterval { circleAt + circling }
    static var noteAt: TimeInterval { liftAt + holding }

    static func steps(_ scene: Scene) -> [Step] {
        var steps = [Step(at: chordAt, beat: .chord(down: true)), Step(at: circleAt, beat: .circle),
                     Step(at: liftAt, beat: .lift), Step(at: noteAt, beat: .openNote),
                     Step(at: noteAt + 0.35, beat: .chord(down: false))]
        var at = noteAt + typingStart
        for count in 1...scene.note.count {
            steps.append(Step(at: at, beat: .type(String(scene.note.prefix(count)))))
            at += perCharacter
        }
        let sent = at + sendAfterTyping
        steps += [Step(at: sent, beat: .send), Step(at: sent + leaveAfterSend, beat: .leave),
                  Step(at: sent + leaveAfterSend + moveOnAfterLeave, beat: .moveOn), Step(at: changeAt, beat: .change)]
        return steps
    }

    static func moveOnAt(_ scene: Scene) -> TimeInterval {
        steps(scene).first { $0.beat == .moveOn }?.at ?? sceneLength
    }

    // MARK: The camera

    /// What the camera looks at: the desktop point at the middle of the screen, and how far in.
    struct Framing: Equatable {
        var center: CGPoint
        var zoom: CGFloat

        static let wide = Framing(center: CGPoint(x: InkDemoDesktop.size.width / 2, y: InkDemoDesktop.size.height / 2), zoom: 1)

        /// Where a desktop point shows on a screen `width` points wide.
        func map(_ point: CGPoint, width: CGFloat) -> CGPoint {
            let scale = width / InkDemoDesktop.size.width * zoom
            let height = width * InkDemoDesktop.size.height / InkDemoDesktop.size.width
            return CGPoint(x: width / 2 + (point.x - center.x) * scale, y: height / 2 + (point.y - center.y) * scale)
        }

        /// The desktop point that shows at `point` on a screen `width` points wide.
        func unmap(_ point: CGPoint, width: CGFloat) -> CGPoint {
            let scale = width / InkDemoDesktop.size.width * zoom
            let height = width * InkDemoDesktop.size.height / InkDemoDesktop.size.width
            return CGPoint(x: center.x + (point.x - width / 2) / scale, y: center.y + (point.y - height / 2) / scale)
        }

        func map(_ rect: CGRect, width: CGFloat) -> CGRect {
            let a = map(rect.origin, width: width), b = map(CGPoint(x: rect.maxX, y: rect.maxY), width: width)
            return CGRect(x: a.x, y: a.y, width: b.x - a.x, height: b.y - a.y)
        }
    }

    enum Shot: Equatable {
        case wide
        case close
    }

    /// In close from just after the scene starts until the pointer moves on, so the camera has settled
    /// before the pen lands and stays still while there is ink.
    static let closeFrom: TimeInterval = 0.25
    /// How long the camera takes to move between framings, at full motion.
    static let cameraSettling: TimeInterval = 0.7
    static func shot(at time: TimeInterval, in scene: Scene) -> Shot {
        time >= closeFrom && time < moveOnAt(scene) ? .close : .wide
    }

    /// How much of the screen's width the part takes in close, before the zoom's limits.
    static let partShare: CGFloat = 0.5
    static let zooms: ClosedRange<CGFloat> = 1.3...2.2
    /// How far right of the part the camera looks, as a share of the screen's width, which leaves the
    /// part left of the middle and room on its right where live ink hangs the note first.
    static let leadRight: CGFloat = 0.16

    /// The close framing for `scene` on a screen `width` points wide: in on the part, kept inside the
    /// desktop.
    static func close(_ scene: Scene, width: CGFloat) -> Framing {
        let part = InkDemoDesktop.frame(of: scene.part)
        let unit = width / InkDemoDesktop.size.width
        let zoom = min(max(width * partShare / (part.width * unit), zooms.lowerBound), zooms.upperBound)
        let scale = unit * zoom
        var center = CGPoint(x: part.midX + width * leadRight / scale, y: part.midY)
        let half = CGSize(width: InkDemoDesktop.size.width / zoom / 2, height: InkDemoDesktop.size.height / zoom / 2)
        center.x = min(max(center.x, half.width), InkDemoDesktop.size.width - half.width)
        center.y = min(max(center.y, half.height), InkDemoDesktop.size.height - half.height)
        return Framing(center: center, zoom: zoom)
    }

    static func framing(_ shot: Shot, in scene: Scene, width: CGFloat) -> Framing {
        shot == .close ? close(scene, width: width) : .wide
    }

    // MARK: The hand

    /// How far the loop stands off the part, in screen points, as a hand leaves room round it.
    static let loopMargin = CGSize(width: 12, height: 9)

    /// The loop round the scene's part, in screen points on a screen `width` points wide, framed as
    /// the scene's close shot frames it.
    static func loop(_ scene: Scene, width: CGFloat) -> [CGPoint] {
        let part = close(scene, width: width).map(InkDemoDesktop.frame(of: scene.part), width: width)
        return InkSamples.handLoop(in: part.insetBy(dx: -loopMargin.width, dy: -loopMargin.height))
    }

    /// Where the pointer waits in `app` between scenes, in desktop points.
    static func rest(in app: App) -> CGPoint {
        let window = InkDemoDesktop.window(app)
        return CGPoint(x: window.minX + window.width * 0.42, y: window.minY + window.height * 0.62)
    }

    /// Where the pointer is at `time` in `scene`, in desktop points, outside the circling, which follows
    /// the pen (`loop`). `landing` and `lifted` are the loop's first and last points in desktop points.
    static func pointer(at time: TimeInterval, in scene: Scene, landing: CGPoint, lifted: CGPoint) -> CGPoint {
        // The scene before left the pointer resting in this scene's app.
        if time < chordAt - 0.05 { return reach(from: rest(in: scene.app), to: landing, progress: time / (chordAt - 0.05)) }
        if time < liftAt { return landing }
        let moveOn = moveOnAt(scene)
        if time < moveOn { return lifted }
        let next = rest(in: part(ofScene: scene.index + 1).app)
        return reach(from: lifted, to: next, progress: (time - moveOn) / moving)
    }

    /// A hand's reach from `from` to `to`: it speeds up and slows to a stop, on a slight arc.
    static func reach(from: CGPoint, to: CGPoint, progress: Double) -> CGPoint {
        let t = CGFloat(min(max(progress, 0), 1))
        // Minimum jerk: how a hand's reach moves along its path.
        let s = t * t * t * (10 - 15 * t + 6 * t * t)
        let dx = to.x - from.x, dy = to.y - from.y
        let bow = 0.12 * sin(.pi * s)
        return CGPoint(x: from.x + dx * s - dy * bow, y: from.y + dy * s + dx * bow)
    }
}
