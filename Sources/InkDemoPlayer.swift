import AppKit
import Combine

/// Plays `InkDemoScript` in the Live Ink tab's masthead: the camera on the simulated desktop, the
/// pointer, and the ink and the note over the screen, made with live ink's own parts as setup's demo
/// makes them (`SetupInkPlayer`). The ink and the note are drawn at their true size over the screen,
/// not through the camera, so they look as they will on the person's own screen. Nothing is sent.
@MainActor
final class InkDemoPlayer: ObservableObject {
    /// What the camera shows now, between the script's framings on a spring.
    @Published private(set) var camera = InkDemoScript.Framing.wide
    /// With Reduce Motion, the camera cuts to each framing instead of moving: each cut is a new value,
    /// which the masthead dissolves to.
    @Published private(set) var cut = 0
    /// The pointer's tip, in the screen's points.
    @Published private(set) var pointer = CGPoint.zero
    @Published private(set) var chordDown = false
    @Published private(set) var returnDown = false
    @Published private(set) var looks = InkDemoScript.Looks()
    @Published private(set) var front = InkDemoScript.App.browser
    @Published private(set) var playing = false

    let stage = SetupInkStage()
    /// The screen's width in points, which the script frames and places the ink for.
    let width: CGFloat

    private var began: CFTimeInterval = 0
    private var lastFrame: CFTimeInterval = 0
    private var scene = InkDemoScript.scene(0)
    private var steps: [InkDemoScript.Step] = []
    private var next = 0
    private var velocity = (x: CGFloat(0), y: CGFloat(0), zoom: CGFloat(0))
    private var circling: (writing: StageWriting, began: CFTimeInterval)?
    private var loop: (mark: Mark, hand: InkHand)?
    private var note: LiveNotePopover?
    /// The loop's first and last points, in desktop points, where the pointer lands and lifts.
    private var landing = CGPoint.zero
    private var lifted = CGPoint.zero

    /// The session the demo's note is aimed at, named for the project in the simulated apps.
    private static let session = AgentDestination(id: "ink-demo-fieldnote", name: "fieldnote",
                                                  address: .claudeSession("ink-demo-fieldnote"), lastUsed: Date())

    init(width: CGFloat) {
        self.width = width
        rewind()
    }

    /// Plays from the first scene while the masthead can be seen. With motion off and Reduce Motion off,
    /// as a script wants, the desktop stays still, as the first scene starts.
    func play() {
        guard !playing else { return }
        let settings = Settings.shared
        guard settings.motionScale > 0 || settings.reduceMotion,
              stage.window?.occlusionState.contains(.visible) ?? true else { return }
        playing = true
        InkMarkLayer.warmUp(scale: stage.window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2)
        began = CACurrentMediaTime()
        lastFrame = began
        start(InkDemoScript.scene(0))
        stage.onFrame = { [weak self] in self?.refreshed(showing: $0) }
        stage.isRunning = true
        Log.write("[settings] live ink demo began")
    }

    /// The tab went: the demo stops, and its ink and note leave with it.
    func stop() {
        guard playing else { return }
        playing = false
        stage.isRunning = false
        clear()
        rewind()
        Log.write("[settings] live ink demo stopped")
    }

    /// The window was covered or uncovered, or the motion settings changed: plays or stops to match.
    func refreshPlaying() {
        let settings = Settings.shared
        let canPlay = (settings.motionScale > 0 || settings.reduceMotion) && stage.window?.occlusionState.contains(.visible) ?? true
        if canPlay { play() } else { stop() }
    }

    /// The first scene's start, wide, as the masthead shows before it plays.
    private func rewind() {
        camera = .wide
        velocity = (0, 0, 0)
        start(InkDemoScript.scene(0))
        pointer = camera.map(InkDemoScript.rest(in: scene.app), width: width)
    }

    /// Takes away whatever a scene left, so the next starts clean even after a late refresh skipped
    /// its end.
    private func clear() {
        stage.marks.hang(nil, place: nil)
        note?.fadeAway()
        note = nil
        circling?.writing.pen.removeFromSuperlayer()
        circling = nil
        loop = nil
        show([])
        focusEnds()
        chordDown = false
        returnDown = false
    }

    private func start(_ scene: InkDemoScript.Scene) {
        if note != nil || loop != nil || circling != nil { clear() }
        self.scene = scene
        steps = InkDemoScript.steps(scene)
        next = 0
        looks = scene.before
        front = scene.app
        let close = InkDemoScript.close(scene, width: width)
        let round = InkDemoScript.loop(scene, width: width)
        landing = close.unmap(round.first ?? .zero, width: width)
        lifted = close.unmap(round.last ?? .zero, width: width)
    }

    private func refreshed(showing now: CFTimeInterval) {
        let dt = now - lastFrame
        lastFrame = now
        let elapsed = now - began
        let index = Int(elapsed / InkDemoScript.sceneLength)
        if index != scene.index { start(InkDemoScript.scene(index)) }
        let time = elapsed - Double(index) * InkDemoScript.sceneLength
        while next < steps.count, steps[next].at <= time {
            run(steps[next].beat, at: now)
            next += 1
        }
        frame(time, dt: dt)
        if let circling {
            var writing = circling.writing
            let finished = writing.draw(at: now, markStyle: Settings.shared.data.ui.markStyle)
            self.circling?.writing = writing
            point(at: writing.hand.position(at: now - circling.began) ?? pointer)
            if finished { lift(writing.hand.points) }
        } else {
            point(at: camera.map(InkDemoScript.pointer(at: time, in: scene, landing: landing, lifted: lifted), width: width))
        }
    }

    /// Moves the pointer only when it moved, since each change draws the masthead again.
    private func point(at place: CGPoint) {
        if place != pointer { pointer = place }
    }

    /// The camera, toward the framing the script wants now.
    private func frame(_ time: TimeInterval, dt: CFTimeInterval) {
        let target = InkDemoScript.framing(InkDemoScript.shot(at: time, in: scene), in: scene, width: width)
        guard target != camera else { return }
        if Settings.shared.reduceMotion {
            camera = target
            velocity = (0, 0, 0)
            cut += 1
            return
        }
        let settling = InkDemoScript.cameraSettling * Settings.shared.motionScale
        let x = Tween.spring(value: camera.center.x, velocity: velocity.x, target: target.center.x, settling: settling, dt: dt)
        let y = Tween.spring(value: camera.center.y, velocity: velocity.y, target: target.center.y, settling: settling, dt: dt)
        let zoom = Tween.spring(value: camera.zoom, velocity: velocity.zoom, target: target.zoom, settling: settling, dt: dt)
        velocity = (x.velocity, y.velocity, zoom.velocity)
        let settled = Tween.settled(value: x.value, velocity: x.velocity, target: target.center.x)
            && Tween.settled(value: y.value, velocity: y.velocity, target: target.center.y)
            && Tween.settled(value: zoom.value, velocity: zoom.velocity, target: target.zoom)
        camera = settled ? target : InkDemoScript.Framing(center: CGPoint(x: x.value, y: y.value), zoom: zoom.value)
    }

    private func run(_ beat: InkDemoScript.Beat, at now: CFTimeInterval) {
        switch beat {
        case .chord(let down):
            chordDown = down
        case .circle:
            let pen = stage.pen()
            let hand = HandStroke(through: InkDemoScript.loop(scene, width: width), duration: InkDemoScript.circling)
            circling = (StageWriting(pen: pen, hand: hand, began: now, writer: InkHand.Pen(feel: Settings.shared.data.ui.inkHandFeel)), now)
            focusBegins(round: hand.points)
        case .lift:
            if let circling { lift(circling.writing.hand.points) }
        case .openNote:
            holdEnds()
            openNote()
        case .type(let words):
            note?.put(words)
        case .send:
            returnDown = true
            note?.send()
            stage.marks.hang(nil, place: nil)
            if let loop { show([loop.mark], pulsing: [loop.mark.id]) }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) { [weak self] in self?.returnDown = false }
        case .leave:
            leave()
        case .moveOn:
            focusEnds()
            front = InkDemoScript.part(ofScene: scene.index + 1).app
            resultArrives(scene)
        case .change:
            looks = scene.after
        }
    }

    /// The pen lifts with the chord held: the loop becomes the ellipse live ink makes of it, and the
    /// hold before the note runs.
    private func lift(_ raw: [CGPoint]) {
        guard let pen = circling?.writing.pen else { return }
        circling = nil
        defer { pen.removeFromSuperlayer() }
        let ui = Settings.shared.data.ui
        guard case .ellipse(let frame) = InkStroke(raw, shortestArrow: ui.shortestArrow) else { return }
        let mark = Mark(geometry: .ellipse(frame))
        guard let hand = InkHand(raw: raw, mark: mark, feel: ui.inkHandFeel) else { return }
        loop = (mark, hand)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        show([mark], drawingOn: [mark.id])
        pen.isHidden = true
        CATransaction.commit()
        holdBegins(mark)
    }

    /// The hold: live ink's light fills the loop back from where the pen lifted until the note opens.
    private func holdBegins(_ loop: Mark) {
        let even = Settings.shared.motionScale == 0
        stage.marks.fillHeld([loop.id: (CACurrentMediaTime(), InkDemoScript.holding)], look: HoldFillBand.Look(Settings.shared.data.ui), even: even)
    }

    /// The loop joined its note: the light fades, as live ink's does.
    private func holdEnds() {
        stage.marks.commitHeldFills(finishing: 0, fade: LiveInk.fillSettle * Settings.shared.motionScale)
    }

    /// The note opens from the loop where live ink would hang it, inside the screen when it fits there.
    private func openNote() {
        guard let loop, let window = stage.window, let screen = stage.globalFrame else { return }
        // The screen first, as live ink keeps a note on the screen it is about; the Settings window when it does not fit there.
        let global = LiveWindows.translated(loop.mark, by: CGVector(dx: screen.minX, dy: screen.minY))
        let content = StateReport.flipped(window.convertToScreen(window.contentLayoutRect))
        let rooms = [screen.insetBy(dx: 4, dy: 4), content.insetBy(dx: 8, dy: 8)]
        guard var place = rooms.lazy.compactMap({
            LiveAnswerLayout.noteHang(LiveNotePopover.placementSize, for: global, scene: LiveAnswerLayout.Scene(room: $0, ink: [global], text: []))
        }).first else { return }
        place.anchor = loop.mark.id
        let note = LiveNotePopover(at: place, target: .session(Self.session))
        note.hanging.ignoresPointer = true
        self.note = note
        FocusReturn.shared.sessionStarting()
        stage.marks.hang(note, place: place.offsetBy(dx: -screen.minX, dy: -screen.minY), takingKeys: false)
        note.reveal()
    }

    /// The ink undraws and the note fades, as they do when the person moves on.
    private func leave() {
        let leave = LiveMarksLayer.popoverLeave(.dismissed)
        note?.fadeAway(after: leave.after, over: leave.fade)
        note = nil
        guard let loop else { return }
        show([loop.mark], finishing: [loop.mark.id: .dismissed])
        DispatchQueue.main.asyncAfter(deadline: .now() + LiveMarksLayer.finishDuration(.dismissed)) { [weak self] in
            guard let self, self.loop?.mark.id == loop.mark.id else { return }
            self.loop = nil
            self.show([])
        }
    }

    private func show(_ marks: [Mark], drawingOn: Set<Mark.ID> = [], pulsing: Set<Mark.ID> = [],
                      finishing: [Mark.ID: LiveMarksLayer.Finish] = [:]) {
        let ui = Settings.shared.data.ui
        stage.marks.show(marks, markStyle: ui.markStyle, textStyle: ui.textStyle, drawingOn: drawingOn, pulsing: pulsing,
                         finishing: finishing, hands: loop.map { [$0.mark.id: $0.hand] } ?? [:])
    }

    // MARK: Parts live ink does not have yet

    /// The pen has landed to draw `round`, in the screen's points: what it circles comes into focus.
    private func focusBegins(round: [CGPoint]) {}

    /// The pointer moves on, and the focus lifts.
    private func focusEnds() {}

    /// The session's answer to `scene`'s note. The part takes the scene's pick without one meanwhile.
    private func resultArrives(_ scene: InkDemoScript.Scene) {}
}
