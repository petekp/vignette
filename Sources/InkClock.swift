import AppKit
import Combine
import Metal
import QuartzCore

/// A layer the clock draws gel into: live ink's marks (`InkMarkLayer`) and a comment's pin, area and
/// rims (`PinGel`).
@MainActor
protocol GelLayer: AnyObject {
    /// In a layer tree on screen, with nothing over it hidden or faded out.
    var isVisible: Bool { get }
    /// Something changed since the last drawing: draw at the next tick, whatever the clock's rate.
    var needsGel: Bool { get }
    /// Whether it takes its colour from the screen behind it (`InkBackdrop`), as live ink does.
    var readsScreen: Bool { get }
    /// Whether the light over the pointer changes it, so it is drawn again when that moves.
    var turnsWithLight: Bool { get }
    /// Whether its material drifts by itself until it comes to rest (`InkRest`).
    var drifts: Bool { get }
    /// Whether it eases at `now`, and so must draw every frame.
    func isEasing(at now: CFTimeInterval) -> Bool
    /// Encodes a drawing at `now`, its material at `time`, into `commands`, for the clock to commit and present.
    func encode(at now: CFTimeInterval, time: CFTimeInterval, into commands: MTLCommandBuffer) -> GelDrawable?
    func settingsChanged()
    func backdropChanged()
}

extension GelLayer {
    var turnsWithLight: Bool { true }
}

/// What a gel layer draws into: its Metal layer's next picture, or a pin gel's pieces.
@MainActor
enum GelDrawable {
    case metal(CAMetalDrawable), pieces(PinGelPieces)

    /// Commits `commands` and shows the `drawables` they draw, all in one transaction. A layer that presents
    /// with its transaction shows a drawable only once it is scheduled. A gel kept in pieces changes several
    /// layers, and in a transaction of its own each gel would cost a commit to the window server.
    static func show(_ drawables: [GelDrawable], drawnBy commands: MTLCommandBuffer) {
        commands.commit()
        commands.waitUntilScheduled()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        drawables.forEach { $0.present() }
        CATransaction.commit()
    }

    private func present() {
        switch self {
        case .metal(let drawable): drawable.present()
        case .pieces(let pieces): pieces.present()
        }
    }
}

/// The clock every gel layer draws from: one display link, running while a layer moves. The light
/// and the currents drift on the material's own time, which runs at `inkGelMotion` times the motion
/// scale, so motion 0 holds them still, and slows to still once nothing stirs the ink (`InkRest`).
/// Drifting ink redraws at about 30 frames a second; ink easing onto its shape, every frame.
@MainActor
final class InkClock: NSObject {
    static let shared = InkClock()

    private var layers: [ObjectIdentifier: Weak] = [:]
    private var link: ScreenLink?
    private var last = CACurrentMediaTime()
    /// Where the light hangs, in the pointer's own coordinates (`LiveInkTap.pointer`).
    var lamp: CGPoint { hanging.place }
    private var hanging = InkLamp(at: LiveInkTap.pointer)
    private var hadShown = false
    private var lastIdle: CFTimeInterval = 0
    private var rest = InkRest(stirredAt: CACurrentMediaTime())
    /// The material's time, in seconds of drift.
    private(set) var time: CFTimeInterval = 0
    private var settingsChanged: AnyCancellable?

    private struct Weak { weak var layer: GelLayer? }

    private override init() {
        super.init()
        // A tweak redraws every gel, and at motion 0 nothing else would.
        settingsChanged = Settings.shared.objectWillChange.sink { [weak self] _ in
            DispatchQueue.main.async { self?.layers.values.forEach { $0.layer?.settingsChanged() } }
        }
    }

    func add(_ layer: GelLayer) {
        if !hadShown { hanging = InkLamp(at: LiveInkTap.pointer) }
        layers[ObjectIdentifier(layer)] = Weak(layer: layer)
        if layer.readsScreen { InkBackdrop.shared.keepFresh() }
        watchPointer()
        stir()
    }

    private func stir() {
        rest.stir(at: CACurrentMediaTime())
        wake()
    }

    /// The gel is lit from the pointer, so a move draws it again, whatever the motion setting: at motion 0 the
    /// light keeps to the pointer with no lag. The link rests while nothing moves, so the
    /// pointer's moves wake it, in Vignette's windows and over every other app's.
    private var pointerWatch: [Any] = []

    private func watchPointer() {
        guard pointerWatch.isEmpty else { return }
        let moves: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged]
        pointerWatch.append(GlobalEvents.shared.add(matching: moves) { [weak self] _ in
            MainActor.assumeIsolated { self?.stir() }
        })
        if let local = NSEvent.addLocalMonitorForEvents(matching: moves, handler: { [weak self] event in
            MainActor.assumeIsolated { self?.stir() }
            return event
        }) { pointerWatch.append(local) }
    }

    private func stopWatchingPointer() {
        pointerWatch.forEach(GlobalEvents.shared.remove)
        pointerWatch = []
    }

    var showsInk: Bool { layers.values.contains { $0.layer.map { $0.readsScreen && $0.isVisible } ?? false } }

    func remove(_ layer: GelLayer) {
        layers[ObjectIdentifier(layer)] = nil
    }

    /// The backdrop was read again: every gel chooses its colour again.
    func backdropChanged() {
        layers.values.forEach { $0.layer?.backdropChanged() }
        wake()
    }

    /// What moves ink on the clock's own refresh, by owner: run at the start of each tick, with the
    /// time that refresh shows, before any gel is drawn. A hand that drew from a display link of its
    /// own presented drawings that often did not reach the screen.
    private var tickers: [ObjectIdentifier: (CFTimeInterval) -> Void] = [:]

    /// Runs `tick` at the start of each refresh for `owner`, or stops with nil. The clock does not rest
    /// while anything is ticking.
    func onTick(_ owner: AnyObject, _ tick: ((CFTimeInterval) -> Void)?) {
        tickers[ObjectIdentifier(owner)] = tick
        if tick != nil { wake() }
    }

    /// What draws once this refresh's tickers have run, by owner. What is added after that waits for the next refresh.
    private var steps: [ObjectIdentifier: () -> Void] = [:]
    private(set) var isTicking = false
    /// How many refreshes have begun.
    private(set) var refreshes = 0

    /// Runs `step` after all of a refresh's tickers, once for `owner` however many of them ask, so springs that move one
    /// picture draw it once.
    func afterTickers(_ owner: AnyObject, _ step: @escaping () -> Void) {
        steps[ObjectIdentifier(owner)] = step
        wake()
    }

    /// Ticks again, after being paused for want of anything moving.
    func wake() {
        if link == nil, !NSScreen.screens.isEmpty { link = ScreenLink(self, #selector(tick(_:))) }
        link?.isPaused = false
    }

    private func runTickers(at target: CFTimeInterval) {
        refreshes += 1
        isTicking = true
        tickers.values.forEach { $0(target) }
        isTicking = false
        let due = steps
        steps = [:]
        due.values.forEach { $0() }
    }

    @objc private func tick(_ link: CADisplayLink) {
        runTickers(at: link.targetTimestamp)
        let now = CACurrentMediaTime()
        let ui = Settings.shared.data.ui
        layers = layers.filter { $0.value.layer != nil }
        let shown = layers.values.compactMap(\.layer).filter(\.isVisible)
        let rate = !shown.contains(where: \.drifts) ? 0 : Settings.shared.motionScale * ui.inkGelMotion * rest.drift(at: now)
        let passed = now - last
        time += min(passed, 0.1) * rate
        last = now
        let idle = rate > 0 && now - lastIdle >= 1.0 / 30
        if idle { lastIdle = now }
        // A light that nothing showed has nowhere to come from.
        let lag = hadShown && ui.inkGelPointerLight > 0 ? Settings.shared.motionScale * ui.inkGelLightLag : 0
        let lampMoved = hanging.follow(LiveInkTap.pointer, for: passed, lag: lag, sway: ui.inkGelLightSway) && ui.inkGelPointerLight > 0
        hadShown = !shown.isEmpty
        var commands: MTLCommandBuffer?, drawn: [GelDrawable] = []
        var moving = lampMoved
        for layer in shown {
            let easing = layer.isEasing(at: now)
            moving = moving || easing
            let needsFrame = (lampMoved && layer.turnsWithLight) || (idle && layer.drifts) || easing || layer.needsGel
            guard needsFrame, let shared = commands ?? InkGel.metal?.queue.makeCommandBuffer() else { continue }
            commands = shared
            if let drawable = layer.encode(at: now, time: time, into: shared) { drawn.append(drawable) }
        }
        // A drawing can start an ease, as a new colour does, so the link must not rest after it.
        let easing = shown.contains { $0.isEasing(at: now) }
        if let commands, !drawn.isEmpty { GelDrawable.show(drawn, drawnBy: commands) }
        // Nothing drifts at motion 0, so the link rests until a layer changes. With no layer showing,
        // it rests and looks again twice a second, since a holder fading back in says nothing here.
        if layers.isEmpty { stopWatchingPointer() }
        if !tickers.isEmpty || !steps.isEmpty {
            return
        } else if layers.isEmpty || (!moving && !easing && rate <= 0 && !shown.contains(where: \.needsGel)) {
            self.link?.isPaused = true
        } else if shown.isEmpty {
            self.link?.isPaused = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                if self?.layers.isEmpty == false { self?.wake() }
            }
        }
    }
}
