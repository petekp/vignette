import Metal
import QuartzCore
import os

/// What the sheets look like from now on. A frame is read from it and the time it will be on screen, so any
/// thread can draw one.
struct PeelScene: @unchecked Sendable {
    let sheets: PeelSheets
    let materials: [ScreenshotKey: PeelMaterials.Material]
    let surround: PeelSurround
    let fade: SIMD4<Double>
    /// How much longer than their numbers say the motions take.
    let seconds: Double
    /// The part of the screen the frames cover, from the screen's top left, y down.
    let area: CGRect
    let scale: CGFloat
    let frames: PeelFrames

    func drawings(at time: TimeInterval) -> [PeelDrawing] {
        sheets.shown(at: time).compactMap { sheet in
            guard let material = materials[sheet.key] else { return nil }
            let look = sheets.look(of: sheet, at: time, seconds: seconds)
            return PeelDrawing(shape: look.shape, place: look.place, scale: look.scale, dim: look.dim, mesh: material.mesh, picture: material.picture,
                               castsShadow: look.castsShadow, touching: look.touching, loose: look.loose, fade: fade)
        }
    }
}

/// Draws the sheets at each refresh without the main thread. `PeelSurface` gives it a new scene when
/// something changes, and it goes on drawing the last one from the time alone. A frame that must reach the screen
/// together with a change of the stack goes back to the main thread, which shows both in one transaction.
///
/// The main thread and the refreshes reach it only through `orders`. The rest is touched only on `PeelRenderer.frames`.
final class PeelPlayer: NSObject, @unchecked Sendable {
    /// What the stack does as a frame reaches the screen.
    struct Change: @unchecked Sendable {
        /// Hears whether the frame could be drawn.
        let make: @MainActor (_ drawn: Bool) -> Void
        /// The display has shown the frame. Runs on a thread of Metal's.
        var shown: (@Sendable () -> Void)?
    }

    struct Frame {
        let drawable: CAMetalDrawable
        let commands: MTLCommandBuffer
    }

    /// A frame the main thread puts on screen, with the layer over `area` and what the stack changes.
    struct HandOver: @unchecked Sendable {
        let frame: Frame?
        let area: CGRect
        let changes: [Change]
        fileprivate let run: Int
    }

    private struct Orders {
        var scene: PeelScene?
        /// The scene has not been drawn yet.
        var isNew = false
        var changes: [Change] = []
        /// The refresh to draw a frame for, until one is drawn or found needless.
        var asked: TimeInterval?
        /// The refresh the last frame was drawn for, and whether the next one looks different.
        var drawn: TimeInterval = 0
        var moves = false
        /// Where the layer is.
        var placed = CGRect.zero
        /// How many times the sheets were cleared. A frame begun before the last time is not shown.
        var run = 0
    }

    private struct Order: @unchecked Sendable {
        let scene: PeelScene
        let time: TimeInterval
        let moves: Bool
        let handsOver: Bool
        let changes: [Change]
        let run: Int
    }

    /// Drawings the display has not shown yet, as many as the layer holds. The display tells of a frame a little
    /// after the next refresh has begun, so with fewer every third refresh gets no drawing.
    private static let mostUnderWay = 3
    /// Metal says nothing about a drawing the display never showed.
    private static let forgotten: CFTimeInterval = 0.1
    /// Two times closer than this are the same refresh, on any display.
    private static let sameRefresh: TimeInterval = 0.002

    let metal = CAMetalLayer()
    private let handOver: @MainActor @Sendable (HandOver) -> Void
    private let orders = OSAllocatedUnfairLock(uncheckedState: Orders())
    private var isHandingOver = false
    private var underWay = 0
    private var lastDrawing: CFTimeInterval = 0

    /// `handOver` puts a frame on screen, and then calls `handedOver`.
    init(handOver: @escaping @MainActor @Sendable (HandOver) -> Void) {
        self.handOver = handOver
        metal.device = PeelRenderer.shared?.device
        metal.pixelFormat = PeelRenderer.pixelFormat
        metal.colorspace = PeelPicture.space
        metal.isOpaque = false
        metal.framebufferOnly = true
        metal.maximumDrawableCount = Self.mostUnderWay
    }

    // MARK: Orders, from any thread

    /// The refresh the last frame was drawn for.
    var drawn: TimeInterval { orders.withLockUnchecked { $0.drawn } }

    /// Frames show `scene` from here on, the first of them together with `changes`.
    func play(_ scene: PeelScene, with changes: [Change]) {
        orders.withLockUnchecked {
            $0.scene = scene
            $0.isNew = true
            $0.changes += changes
        }
    }

    /// Draws the frame that will be on screen at `time`. A refresh gets one, however often it is asked for, and none
    /// when nothing in it has changed.
    func draw(at time: TimeInterval) {
        orders.withLockUnchecked { $0.asked = max($0.asked ?? time, time) }
        PeelRenderer.shared?.frames.async { self.drawNext() }
    }

    @objc func refresh(_ link: CADisplayLink) { draw(at: link.targetTimestamp) }

    /// The changes no frame has been drawn for, which no frame will make now.
    func takeChanges() -> [Change] {
        orders.withLockUnchecked { orders in
            defer { orders.changes = [] }
            return orders.changes
        }
    }

    /// Nothing is drawn until the next scene, whose first frame is handed over.
    func stop() {
        orders.withLockUnchecked {
            $0.scene = nil
            $0.asked = nil
            $0.moves = false
            $0.placed = .zero
            $0.run += 1
        }
    }

    /// Whether the sheets `handOver` shows are still wanted. Its layer is then in its place.
    func places(_ handOver: HandOver) -> Bool {
        orders.withLockUnchecked { orders in
            guard handOver.frame != nil, handOver.run == orders.run else { return false }
            orders.placed = handOver.area
            return true
        }
    }

    /// The main thread is done with a frame, and its transaction is on its way.
    func handedOver(_ handOver: HandOver, shown: Bool) {
        PeelRenderer.shared?.frames.async { [self] in
            isHandingOver = false
            if handOver.frame != nil, !shown { presented() } else { drawNext() }
        }
    }

    /// Lets the layer's drawings go once it has been hidden.
    func releaseMemory() { PeelRenderer.shared?.frames.async { self.resize(to: CGSize(width: 1, height: 1)) } }

    // MARK: Frames, on `PeelRenderer.frames`

    private func drawNext() {
        // A refresh asked for meanwhile is drawn as soon as the main thread is done.
        guard !isHandingOver, let renderer = PeelRenderer.shared else { return }
        let now = CACurrentMediaTime()
        if now - lastDrawing > Self.forgotten { underWay = 0 }
        guard let order = nextOrder(hasRoom: underWay < Self.mostUnderWay) else { return }
        lastDrawing = now
        isHandingOver = order.handsOver
        let frame = frame(of: order, renderer: renderer)
        if frame != nil { underWay += 1 } else { redraw(after: order) }
        if order.handsOver {
            let done = HandOver(frame: frame, area: order.scene.area, changes: order.changes, run: order.run)
            DispatchQueue.main.async { MainActor.assumeIsolated { self.handOver(done) } }
        }
    }

    /// The frame for `order` could not be drawn, so the next refresh tries again.
    private func redraw(after order: Order) {
        orders.withLockUnchecked { if $0.run == order.run { $0.isNew = true } }
    }

    /// What to draw for the refresh asked for, or nil when it needs no frame or already has one. A change that comes
    /// after its refresh was drawn waits for the next, so no refresh loses its frame to another's. Without room the
    /// refresh stays asked for, until the display has shown a drawing.
    private func nextOrder(hasRoom: Bool) -> Order? {
        orders.withLockUnchecked { orders in
            guard let time = orders.asked else { return nil }
            guard let scene = orders.scene, time > orders.drawn + Self.sameRefresh else {
                orders.asked = nil
                return nil
            }
            let handsOver = !orders.changes.isEmpty || scene.area != orders.placed
            let moves = scene.sheets.isMoving(at: time)
            let looksDifferent = handsOver || orders.isNew || orders.moves || moves
            guard handsOver || hasRoom || !looksDifferent else { return nil }
            orders.asked = nil
            guard looksDifferent else { return nil }
            defer {
                orders.changes = []
                orders.isNew = false
                orders.drawn = time
                orders.moves = moves
            }
            return Order(scene: scene, time: time, moves: moves, handsOver: handsOver, changes: orders.changes, run: orders.run)
        }
    }

    private func frame(of order: Order, renderer: PeelRenderer) -> Frame? {
        let scene = order.scene, area = scene.area
        resize(to: CGSize(width: area.width * scene.scale, height: area.height * scene.scale), handsOver: order.handsOver)
        guard let drawable = metal.nextDrawable(), let commands = renderer.queue.makeCommandBuffer() else { return nil }
        renderer.draw(scene.drawings(at: order.time), surround: scene.surround, area: area, into: drawable.texture, with: commands)
        commands.addCompletedHandler { [frames = scene.frames] in frames.gpuTimes.add($0.gpuEndTime - $0.gpuStartTime) }
        drawable.addPresentedHandler { [weak self, frames = scene.frames, due = order.handsOver ? nil : order.time, moves = order.moves, shown = order.changes.compactMap(\.shown)] drawable in
            frames.add(drawable.presentedTime, due: due, moves: moves)
            shown.forEach { $0() }
            PeelRenderer.shared?.frames.async { self?.presented() }
        }
        if !order.handsOver { commands.present(drawable) }
        commands.commit()
        // A layer that presents with its transaction shows a drawable only once it is scheduled.
        if order.handsOver { commands.waitUntilScheduled() }
        return Frame(drawable: drawable, commands: commands)
    }

    private func presented() {
        underWay = max(0, underWay - 1)
        drawNext()
    }

    private func resize(to size: CGSize, handsOver: Bool? = nil) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if metal.drawableSize != size { metal.drawableSize = size }
        if let handsOver, metal.presentsWithTransaction != handsOver { metal.presentsWithTransaction = handsOver }
        CATransaction.commit()
    }
}
