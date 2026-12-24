import AppKit
import Combine
import SwiftUI

// MARK: Playing the demo

/// Plays `SetupInkDemo` on the page's stage with live ink's own parts: the pen for the title,
/// `LivePinPress` and `LivePin` for the box, `LiveNotePopover` for the note, and `LiveMarksLayer`'s
/// thinking light and leaving. Nothing is sent and nothing is captured: the note's targets after its
/// responder are the demo's own.
@MainActor
final class SetupInkPlayer: ObservableObject {
    @Published private(set) var keysDown = false
    @Published private(set) var keysGrown = false
    @Published private(set) var wordsShown = false
    /// How far the second line has moved down, out of the note's way.
    @Published private(set) var lineTwoDrop: CGFloat = 0
    let stage = SetupInkStage()

    static let titleAnchor = "title"
    static let keysAnchor = "keys"
    static let lineAnchors = ["line1", "line2"]

    /// The page's parts, in the stage's points.
    private var title = CGRect.zero
    private var keys = CGRect.zero
    private var lines: [CGRect] = []
    private var played = false
    private var loggedWindow = false
    private var began: CFTimeInterval = 0
    private var next = SetupInkDemo.steps.count
    private var writing: [StageWriting] = []
    private var titlePens: [InkMarkLayer] = []
    private lazy var pointer = DemoPointer(on: stage)
    /// The pointer's way under way, and when it began.
    private var moving: (hand: HandStroke, began: CFTimeInterval)?
    private var press: LivePinPress?
    private var pin: Mark?
    private var note: LiveNotePopover?
    /// Which agent the note starts on: Codex where only Codex can answer, else Claude.
    var responders: ResponderStatus?

    /// The demo's targets after its responder: a Codex thread, then the note's Claude Code session.
    private static let sessions: [AgentDestination] = {
        let now = Date()
        return [AgentDestination(id: "setup-demo-codex", name: "inbox", address: .codexThread(uuid: "setup-demo-codex"), lastUsed: now),
                AgentDestination(id: "setup-demo-claude", name: "vignette", address: .claudeSession("setup-demo-claude"),
                                 lastUsed: now.addingTimeInterval(-60))]
    }()

    private var stepsAreDone: Bool { next >= SetupInkDemo.steps.count && writing.isEmpty && moving == nil }

    func place(_ rects: [String: CGRect]) {
        if let title = rects[Self.titleAnchor] { self.title = title }
        lines = Self.lineAnchors.compactMap { rects[$0] }
        if let keys = rects[Self.keysAnchor] { self.keys = keys }
        if played, stepsAreDone { rest() }
    }

    /// Plays the demo the first time the page appears. After that, and with motion off, shows the
    /// page as the demo leaves it.
    func play() {
        guard !played else { return rest() }
        played = true
        guard Settings.shared.motionScale > 0 else { return rest() }
        // Before the title's first stroke, which would otherwise wait for the gel's first drawing.
        InkMarkLayer.warmUp(scale: stage.window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2)
        began = CACurrentMediaTime()
        next = 0
        stage.onFrame = { [weak self] in self?.refreshed(showing: $0) }
        stage.isRunning = true
        Log.write("[setup] live ink demo began")
    }

    /// The page went: the demo stops, and its pin and note leave with it.
    func stop() {
        stage.isRunning = false
        stage.marks.hang(nil, place: nil)
        note?.fadeAway()
        note = nil
        guard !stepsAreDone || pin != nil else { return }
        next = SetupInkDemo.steps.count
        writing = []
        // A title cut short is written whole the next time the page appears.
        titlePens.forEach { $0.removeFromSuperlayer() }
        titlePens = []
        moving = nil
        press = nil
        pin = nil
        pointer.show(false)
        show([])
        keysDown = false
        lineTwoDrop = 0
        Log.write("[setup] live ink demo stopped")
    }

    /// The page as the demo leaves it: the title written, the words in and the keys grown.
    private func rest() {
        if titlePens.isEmpty, title != .zero { titlePens = SetupInkTitle.written(on: stage, in: title.origin) }
        wordsShown = true
        keysGrown = true
    }

    /// Each refresh, the demo as it stands at `now`, when that refresh shows: timed by the callback,
    /// the hand moved by one, two or three of its events a frame.
    private func refreshed(showing now: CFTimeInterval) {
        if !loggedWindow, let frame = stage.window.map({ StateReport.flipped($0.frame) }) {
            loggedWindow = true
            Log.write("[setup] live ink demo window=\([frame.minX, frame.minY, frame.width, frame.height].map { String(Int($0)) }.joined(separator: ","))")
        }
        while next < SetupInkDemo.steps.count, SetupInkDemo.steps[next].at <= now - began {
            run(SetupInkDemo.steps[next].beat, at: now)
            next += 1
        }
        write(at: now)
        movePointer(at: now)
        if stepsAreDone { stage.isRunning = false }
    }

    private func run(_ beat: SetupInkDemo.Beat, at now: CFTimeInterval) {
        switch beat {
        case .write(let index):
            let stroke = SetupInkTitle.write(index, on: stage, in: title.origin, at: now)
            titlePens.append(stroke.pen)
            writing.append(stroke)
        case .showWords:
            wordsShown = true
        case .chord(let down):
            keysDown = down
        case .reach:
            let corner = box.origin
            let start = CGPoint(x: corner.x + Self.pointerComesFrom.x, y: corner.y + Self.pointerComesFrom.y)
            moving = (HandStroke(through: [start, corner], duration: SetupInkDemo.reaching), now)
            pointer.move(to: start)
            pointer.show(true)
        case .drag:
            press = LivePinPress(at: box.origin)
            moving = (HandStroke(through: [box.origin, CGPoint(x: box.maxX, y: box.maxY)], duration: SetupInkDemo.dragging), now)
        case .type(let words):
            // macOS hides the pointer as a person types.
            pointer.show(false)
            note?.put(words)
        case .nextTarget:
            note?.step(backward: false)
        case .send:
            note?.send()
            // Asked, it stays where it hangs until the session has it, as live ink's does.
            stage.marks.hang(nil, place: nil)
            if let pin { show([pin], pulsing: [pin.id]) }
        case .leave:
            leave()
        case .growKeys:
            keysGrown = true
        }
    }

    /// Draws each stroke of the title under way as far as its hand has got, and lets go of those it has finished.
    private func write(at now: CFTimeInterval) {
        let markStyle = Settings.shared.data.ui.markStyle
        for index in writing.indices.reversed() where writing[index].draw(at: now, markStyle: markStyle) {
            writing.remove(at: index)
        }
    }

    /// The box the hand drags: round the keys, short of the words either side of them.
    private var box: CGRect { keys.insetBy(dx: -1, dy: -7) }
    /// Where the pointer comes in from, past the corner the box starts at, in points.
    private static let pointerComesFrom = CGPoint(x: 120, y: 90)

    /// Moves the pointer as far as its hand has got, and the box with it while it presses.
    private func movePointer(at now: CFTimeInterval) {
        guard let moving, let point = moving.hand.position(at: now - moving.began) else { return }
        pointer.move(to: point)
        press?.move(to: point, dragDistance: Settings.shared.data.ui.dragDistance)
        if let area = press?.area { showPin(at: area) }
        guard now - moving.began >= moving.hand.duration else { return }
        self.moving = nil
        if let press { placePin(press) }
    }

    /// The box as far as it is dragged, with its pin.
    private func showPin(at place: Pin.Place) {
        let markStyle = Settings.shared.data.ui.markStyle
        let id = pin?.id ?? UUID()
        let mark = Mark(id: id, LivePin(number: 1, at: place, on: stage.bounds, markStyle: markStyle), markStyle: markStyle)
        let isNew = pin == nil
        pin = mark
        show([mark], drawingOn: isNew ? [id] : [])
    }

    /// The button comes up: the pin takes its place, and its note opens at once.
    private func placePin(_ press: LivePinPress) {
        self.press = nil
        showPin(at: press.placed(smallest: Settings.shared.data.ui.smallestRectangle))
        openNote()
    }

    /// The note opens from the pin where live ink would hang it, with the demo's targets.
    private func openNote() {
        guard let pin, let window = stage.window, let origin = stage.globalOrigin else { return }
        let global = LiveWindows.translated(pin, by: CGVector(dx: origin.x, dy: origin.y))
        // The note hangs inside the window, where the page is: with no screen, the rule keeps it in the room.
        let content = StateReport.flipped(window.convertToScreen(window.contentLayoutRect))
        // It hangs clear of the title, as it does of an answer on the screen.
        let scene = LiveAnswerLayout.Scene(room: content.insetBy(dx: 8, dy: 8), ink: [global], text: [], notes: [title.offsetBy(dx: origin.x, dy: origin.y)])
        guard var place = LiveAnswerLayout.fieldHang(LiveNotePopover.placementSize, for: global, style: Settings.shared.data.ui.markStyle.pin,
                                                     scene: scene) else { return }
        place.anchor = pin.id
        let note = LiveNotePopover(at: place)
        let agent = responders?.namedAgent ?? .claude
        note.offer([.able(agent)], conversing: nil)
        note.setSessions(DestinationChoice.Candidates(destinations: Self.sessions, complete: true, fresh: true))
        Log.write("[setup] live ink demo note responder=\(agent.rawValue)")
        self.note = note
        let staged = place.offsetBy(dx: -origin.x, dy: -origin.y)
        // A press on the note takes the keys, and letting go of them goes back to the setup window.
        FocusReturn.shared.sessionStarting()
        stage.marks.hang(note, place: staged, takingKeys: false)
        guard let lineTwo = lines.dropFirst().first, staged.body.intersects(lineTwo) else { return note.reveal() }
        // The line makes room first, and the note comes in once it has moved.
        lineTwoDrop = staged.body.maxY + Self.lineTwoGap - lineTwo.minY
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.makingRoom * Settings.shared.motionScale) { [weak self, weak note] in
            guard let note, self?.note === note else { return }
            note.reveal()
        }
    }

    /// Between the note and the second line below it, in points.
    private static let lineTwoGap: CGFloat = 10
    /// How long the second line takes to move out of the note's way at full motion.
    static let makingRoom: CFTimeInterval = 0.3

    /// The session has the note: the pin and the note leave, as they leave a window in live ink.
    private func leave() {
        guard let pin else { return }
        show([pin], finishing: [pin.id: .dismissed])
        let leave = LiveMarksLayer.popoverLeave(.dismissed)
        // The second line comes back once the note has gone from over its place.
        note?.fadeAway(after: leave.after, over: leave.fade) { [weak self] in
            guard let self, self.note == nil else { return }
            self.lineTwoDrop = 0
        }
        note = nil
        DispatchQueue.main.asyncAfter(deadline: .now() + LiveMarksLayer.finishDuration(.dismissed)) { [weak self] in
            guard let self, self.pin?.id == pin.id else { return }
            self.pin = nil
            self.show([])
            Log.write("[setup] live ink demo done")
        }
    }

    private func show(_ marks: [Mark], drawingOn: Set<Mark.ID> = [], pulsing: Set<Mark.ID> = [],
                      finishing: [Mark.ID: LiveMarksLayer.Finish] = [:]) {
        let ui = Settings.shared.data.ui
        stage.marks.show(marks, markStyle: ui.markStyle, textStyle: ui.textStyle, drawingOn: drawingOn, pulsing: pulsing, finishing: finishing)
    }
}

/// The demo's pointer: macOS's own arrow at its true size, drawn over the stage's marks.
@MainActor
private final class DemoPointer {
    private let layer = CALayer()
    private let hotSpot: CGPoint

    init(on stage: SetupInkStage) {
        let arrow = NSCursor.arrow
        let scale = stage.window?.backingScaleFactor ?? 2
        hotSpot = arrow.hotSpot
        layer.anchorPoint = .zero
        layer.bounds.size = arrow.image.size
        layer.contentsScale = scale
        layer.contents = arrow.image.layerContents(forContentsScale: scale)
        layer.opacity = 0
        layer.zPosition = 1
        stage.layer?.addSublayer(layer)
    }

    /// Puts the arrow's tip at `point`, in the stage's points.
    func move(to point: CGPoint) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.position = CGPoint(x: point.x - hotSpot.x, y: point.y - hotSpot.y)
        CATransaction.commit()
    }

    /// Fades the arrow in or out.
    func show(_ shown: Bool) {
        let opacity: Float = shown ? 1 : 0
        guard layer.opacity != opacity else { return }
        CATransaction.begin()
        CATransaction.setAnimationDuration(0.2 * Settings.shared.motionScale)
        layer.opacity = opacity
        CATransaction.commit()
    }
}

// MARK: The pages

/// Setup's live ink page: the title written in ink, what live ink is, and whether to use it. The
/// demo plays once when it appears.
struct LiveInkPage: View {
    @ObservedObject var player: SetupInkPlayer
    /// Says which agent to ask, or why Claude cannot answer when neither can (`askLine`).
    @ObservedObject var responders: ResponderStatus
    @ObservedObject private var settings = Settings.shared
    @StateObject private var held = HeldModifiers()

    var body: some View {
        VStack(spacing: 14) {
            Color.clear
                .frame(width: SetupInkTitle.size.width, height: SetupInkTitle.size.height)
                .inkAnchor(SetupInkPlayer.titleAnchor)
                .accessibilityElement()
                .accessibilityLabel("Live Ink")
                .accessibilityAddTraits(.isHeader)
                .padding(.top, 52)
            VStack(spacing: 10) {
                HStack(spacing: 0) {
                    Text("Hold ").opacity(words)
                    keys.inkAnchor(SetupInkPlayer.keysAnchor)
                    Text(" and click anything on your screen.").opacity(words)
                }
                .font(.system(size: 15))
                // As tall as the grown keys from the start, so only the line's words move as they grow.
                .frame(height: SetupInkKeys.grown)
                .inkAnchor(SetupInkPlayer.lineAnchors[0])
                // With no room for a third line, why Claude cannot answer takes this one's place.
                Text(responders.askLine)
                    .foregroundStyle(.secondary).multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true).frame(maxWidth: 340)
                    .contentTransition(.opacity)
                    .opacity(words)
                    .inkAnchor(SetupInkPlayer.lineAnchors[1])
                    .offset(y: player.lineTwoDrop)
                    .animation(Anim.spring(SetupInkPlayer.makingRoom * settings.motionScale), value: player.lineTwoDrop)
            }
            .animation(Anim.spring(0.5 * settings.motionScale), value: player.wordsShown)
            .animation(Anim.spring(0.5 * settings.motionScale), value: responders.askLine)
            .animation(Anim.spring(SetupInkDemo.growing * settings.motionScale, bounce: 0.2), value: player.keysGrown)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .inkStage(player.stage) { player.place($0) }
        .onAppear {
            held.start()
            player.responders = responders
            player.play()
        }
        .onDisappear {
            held.stop()
            player.stop()
        }
    }

    private var words: Double { player.wordsShown ? 1 : 0 }

    private var keys: some View {
        let size = player.keysGrown ? SetupInkKeys.grown : SetupInkKeys.size
        let pair = settings.data.liveInkChordChoice.keys
        return HStack(spacing: SetupInkKeys.spacing(height: size)) {
            ForEach(pair, id: \.glyph) { cap in
                key(cap.glyph, down: player.keysDown || held.flags.contains(cap.flag), size: size)
            }
        }
        .padding(.horizontal, SetupInkKeys.padding)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(pair.map(\.name).joined(separator: " and "))
    }

    /// A key, lit in the ink's colour while it is held.
    private func key(_ glyph: String, down: Bool, size: CGFloat) -> some View {
        let ink = (SRGB(hex: settings.data.ui.inkGelLight) ?? SRGB(hex: UITweaks().inkGelLight)!).cgColor
        return KeyboardKey(width: SetupInkKeys.width(height: size), height: size, down: down, motion: settings.motionScale, inset: 0, light: Color(cgColor: ink)) {
            Text(glyph).font(.system(size: size * 0.5, weight: .medium))
        }
    }
}

