import AppKit
import SwiftUI

/// A debug window for tuning how a live comment looks and moves, and for comparing ways for it to finish. One comment
/// plays through its life on a sample page, from the press that places it to its work being done, and can be slowed,
/// held at any moment and played again. The sliders are the settings real comments draw with, so a value chosen here
/// is the one they show. The ways to finish are only here: a real comment still leaves as it did. Opened
/// from the tweak panel.
@MainActor
final class AnnotationStudioController: NSObject, NSWindowDelegate {
    private var panel: NSPanel?
    private let model = AnnotationStudioModel()

    func show() {
        let p = panel ?? make()
        p.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        model.start()
    }

    private func make() -> NSPanel {
        let p = NSPanel(contentRect: NSRect(origin: .zero, size: AnnotationStudioView.size),
                        styleMask: [.titled, .closable, .resizable, .utilityWindow], backing: .buffered, defer: false)
        p.title = "Annotation Studio"
        p.isFloatingPanel = true
        p.level = .floating
        p.hidesOnDeactivate = false
        p.isReleasedWhenClosed = false
        p.delegate = self
        p.contentView = NSHostingView(rootView: AnnotationStudioView(model: model, playhead: model.playhead))
        p.center()
        panel = p
        return p
    }

    func windowWillClose(_ notification: Notification) {
        model.stop()
        DispatchQueue.main.async { FocusReturn.shared.restore(reason: "annotation studio closed") }
    }
}

/// Where the comment is in its life, as the window's scrubber shows it. Apart from the model, so that only the
/// scrubber is laid out again as it plays.
@MainActor
final class AnnotationStudioPlayhead: ObservableObject {
    @Published fileprivate(set) var shown: Double = 0
}

@MainActor
final class AnnotationStudioModel: ObservableObject {
    /// What plays again once the comment is gone. `finish` goes back to the thinking light just before it.
    enum Repeats: Hashable { case nothing, finish, all }

    @Published var scene = AnnotationStudioStage.Scene() {
        didSet {
            guard scene != oldValue else { return }
            jumped = true
            // The drag that places an area comes before everything else, so the comment stays at the same moment.
            time = min(max(time + life.drag - AnnotationStudioStage.life(of: oldValue).drag, 0), life.length)
            if scene.finish != oldValue.finish { go(to: .done) }
        }
    }
    @Published var speed = 1.0
    @Published var isHeld = false
    @Published var repeats = Repeats.finish
    let stage = AnnotationStudioStage()
    let playhead = AnnotationStudioPlayhead()

    private var time: Double = 0
    private var jumped = true
    private var lastTick: CFTimeInterval?
    private var lastPublished: CFTimeInterval = 0
    /// The slowest step on the main thread and the longest wait between refreshes since the comment last started.
    private var slowest: (step: Double, wait: Double) = (0, 0)
    /// The slowest step logged for each finish: only a slower one is logged again.
    private var logged: [CommentFinish: Double] = [:]

    private static let beforeFinish: Double = 0.7

    var life: AnnotationStudioLife { AnnotationStudioStage.life(of: scene) }

    func start() {
        InkClock.shared.onTick(stage) { [weak self] in self?.tick($0) }
        replay()
    }

    func stop() {
        InkClock.shared.onTick(stage, nil)
        stage.close()
        lastTick = nil
    }

    func replay() { play(from: 0) }

    /// Plays from where `stage` begins.
    func go(to stage: AnnotationStudioLife.Stage) { play(from: life.start(of: stage)) }

    private func play(from start: Double) {
        put(at: start)
        isHeld = false
    }

    /// Holds the comment `time` seconds into its life.
    func hold(at time: Double) {
        isHeld = true
        put(at: time)
    }

    func holdOrPlay() {
        if isHeld, time >= life.length { return replay() }
        isHeld.toggle()
    }

    private func put(at moment: Double) {
        time = min(max(moment, 0), life.length)
        jumped = true
        slowest = (0, 0)
        playhead.shown = time
    }

    private func tick(_ now: CFTimeInterval) {
        let wait = lastTick.map { now - $0 } ?? 0
        lastTick = now
        if !isHeld { advance(by: min(wait, 0.1) * speed) }
        let began = CACurrentMediaTime()
        stage.show(scene, at: time, jumped: jumped)
        // The first drawing after a jump makes layers that playing on does not.
        if !jumped, !isHeld { slowest = (max(slowest.step, CACurrentMediaTime() - began), max(slowest.wait, wait)) }
        jumped = false
        if now - lastPublished > 1.0 / 20 {
            lastPublished = now
            if playhead.shown != time { playhead.shown = time }
        }
    }

    private func logSlowest() {
        guard slowest.step > logged[scene.finish] ?? 0 else { return }
        logged[scene.finish] = slowest.step
        Log.write(String(format: "[annotation-studio] %@ slowest step %.1f ms, longest wait %.1f ms", scene.finish.rawValue, slowest.step * 1000, slowest.wait * 1000))
    }

    private func advance(by step: Double) {
        let life = life
        time += step
        guard time >= life.length else { return }
        logSlowest()
        switch repeats {
        case .nothing:
            time = life.length
            isHeld = true
        case .finish: put(at: life.start(of: .done) - Self.beforeFinish)
        case .all: put(at: 0)
        }
    }
}
