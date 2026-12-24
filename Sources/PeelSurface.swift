import AppKit
import SwiftUI

/// When the display showed each frame of one run of sheets, added from Metal's threads.
final class PeelFrames: @unchecked Sendable {
    private let lock = NSLock()
    private var shown: [CFTimeInterval] = []
    @MainActor private var asked: CFTimeInterval?
    @MainActor private var wait: CFTimeInterval?

    func add(_ time: CFTimeInterval) {
        guard time > 0 else { return }
        lock.withLock { shown.append(time) }
    }

    /// The first delete of the run, and its sheet's first moving frame.
    @MainActor func ask() { asked = asked ?? CACurrentMediaTime() }
    @MainActor func start(_ time: CFTimeInterval) { wait = wait ?? asked.map { time - $0 } }

    /// `start-ms=<w> frames=<n> late=<n> longest-ms=<m>`. A frame is late when it came more than one and a half
    /// refreshes of `period` seconds after the one before.
    @MainActor func summary(period: CFTimeInterval) -> String {
        let times = lock.withLock { shown.sorted() }
        let gaps = zip(times.dropFirst(), times).map { $0 - $1 }
        return String(format: "start-ms=%.0f frames=%d late=%d longest-ms=%.1f", (wait ?? 0) * 1000, times.count, gaps.filter { $0 > period * 1.5 }.count, (gaps.max() ?? 0) * 1000)
    }
}

/// The window sheets are drawn in: over the stack, over nothing else's clicks, and as large as the
/// stack's screen, so a sheet ends at that screen's edge. Its Metal layer covers only the part the
/// sheets need. The frames are drawn on `PeelRenderer.frames`.
@MainActor
final class PeelSurface {
    /// Drawings the display has not shown yet, as many as the layer holds. The display tells of a frame a little
    /// after the next refresh has begun, so with fewer every third refresh gets no drawing.
    private static let mostUnderWay = 3
    /// Metal says nothing about a drawing the display never showed.
    private static let forgotten: CFTimeInterval = 0.1

    let chrome = PeelChrome()
    let gpuTimes = GPUTimes()
    /// The frames of the run of sheets now on screen.
    var frames = PeelFrames()
    private let panel: NSPanel
    private let layer = PeelLayer()
    private let hosting: NSView
    private var screen = CGRect.zero
    private var scale: CGFloat = 1
    /// The part of the screen the layer covers, from the screen's top left, y down.
    private(set) var area = CGRect.zero
    /// The layer has not been placed over `area` yet.
    private var moved = false
    /// A frame that reaches the screen with a change of the stack is being drawn.
    private(set) var isHandingOver = false
    private var isDrawing = false
    private var underWay = 0
    private var lastDrawing: CFTimeInterval = 0
    /// How many times the sheets were cleared. A frame begun before the last time is not shown.
    private var clears = 0

    init() {
        panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        // Above the stack's own level: a click on the stack orders its window to the front of that level.
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none
        let view = NSView()
        view.wantsLayer = true
        layer.metal.device = PeelRenderer.shared?.device
        layer.metal.pixelFormat = PeelRenderer.pixelFormat
        layer.metal.colorspace = PeelPicture.space
        layer.metal.isOpaque = false
        layer.metal.framebufferOnly = true
        layer.metal.maximumDrawableCount = Self.mostUnderWay
        layer.metal.isHidden = true
        layer.metal.zPosition = -1
        layer.metal.actions = Dictionary(uniqueKeysWithValues: ["position", "bounds", "hidden", "contents", "contentsScale"].map { ($0, NSNull()) })
        view.layer?.addSublayer(layer.metal)
        hosting = NSHostingView(rootView: PeelChromeView(chrome: chrome))
        hosting.autoresizingMask = [.width, .height]
        view.addSubview(hosting)
        panel.contentView = view
    }

    /// Puts the window over `stack`, on its screen.
    func orderIn(over stack: NSWindow, on screen: NSScreen) {
        self.screen = screen.frame
        scale = screen.backingScaleFactor
        layer.metal.contentsScale = scale
        if panel.frame != screen.frame { panel.setFrame(screen.frame, display: false) }
        if stack.isVisible { panel.order(.above, relativeTo: stack.windowNumber) }
    }

    func orderOut() { panel.orderOut(nil) }

    /// Makes the layer reach over `wanted` from its next drawing.
    func cover(_ wanted: CGRect) {
        let was = area
        defer { if area != was { moved = true } }
        let step: CGFloat = 64
        let whole = CGRect(origin: .zero, size: screen.size)
        let reach = area.isEmpty ? wanted : area.union(wanted)
        let left = floor(reach.minX / step) * step, top = floor(reach.minY / step) * step
        area = CGRect(x: left, y: top, width: ceil(reach.maxX / step) * step - left, height: ceil(reach.maxY / step) * step - top)
            .intersection(whole)
        if area.isNull { area = .zero }
    }

    /// Draws a frame, and leaves it out when the display has not taken the last ones. With `change` it
    /// reaches the screen together with what `change` does to the stack, and is never left out;
    /// `change` hears whether it could be drawn. `shown` runs once the display has shown it, on a thread of Metal's.
    func draw(_ sheets: [PeelDrawing], surround: PeelSurround, shown: (@Sendable () -> Void)? = nil, with change: ((_ drawn: Bool) -> Void)? = nil) {
        guard !isHandingOver else { return }
        guard let renderer = PeelRenderer.shared, area.width > 0, area.height > 0 else { return change?(false) ?? () }
        let now = CACurrentMediaTime(), handsOver = change != nil || moved
        if now - lastDrawing > Self.forgotten { underWay = 0 }
        guard handsOver || (!isDrawing && underWay < Self.mostUnderWay) else { return }
        moved = false
        isDrawing = true
        isHandingOver = handsOver
        lastDrawing = now
        let run = clears, area = area, scale = scale, layer = layer, gpuTimes = gpuTimes, frames = frames
        renderer.frames.async { [weak self] in
            let made = layer.frame(of: sheets, surround: surround, area: area, scale: scale, handsOver: handsOver, renderer: renderer)
            if let made {
                made.commands.addCompletedHandler { gpuTimes.add($0.gpuEndTime - $0.gpuStartTime) }
                made.drawable.addPresentedHandler { [weak self] drawable in
                    frames.add(drawable.presentedTime)
                    shown?()
                    DispatchQueue.main.async { MainActor.assumeIsolated { self?.presented() } }
                }
                if !handsOver { made.commands.present(made.drawable) }
                made.commands.commit()
                // A layer that presents with its transaction shows a drawable only once it is scheduled.
                if handsOver { made.commands.waitUntilScheduled() }
            }
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self?.drew(made, over: handsOver ? area : nil, isLate: self?.clears != run, change) }
            }
        }
    }

    /// The frame is on its way to the display, or with `area` waits to go there with this turn's changes.
    private func drew(_ made: PeelLayer.Frame?, over area: CGRect?, isLate: Bool, _ change: ((Bool) -> Void)?) {
        isDrawing = false
        let made = isLate ? nil : made
        if made != nil { underWay += 1 }
        guard let area else { return }
        isHandingOver = false
        // One transaction holds the drawing and what the stack changes, so both show in the same refresh.
        CATransaction.begin()
        defer { CATransaction.commit() }
        if let made {
            layer.metal.isHidden = false
            layer.metal.frame = CGRect(x: area.minX, y: screen.height - area.maxY, width: area.width, height: area.height)
            made.drawable.present()
        } else {
            moved = true
        }
        guard let change else { return }
        change(made != nil)
        hosting.layoutSubtreeIfNeeded()
    }

    private func presented() { underWay = max(0, underWay - 1) }

    /// The last sheet is gone: nothing is drawn.
    func clear() {
        guard !area.isEmpty else { return }
        clears += 1
        layer.metal.isHidden = true
        area = .zero
    }

    /// Lets the layer's drawings go once it has been hidden.
    func releaseMemory() { PeelRenderer.shared?.frames.async { [layer] in layer.resize(to: CGSize(width: 1, height: 1)) } }
}

/// The Metal layer. `PeelSurface` places and shows it on the main thread, and what a frame needs of it
/// is touched only on `PeelRenderer.frames`.
private final class PeelLayer: @unchecked Sendable {
    struct Frame: @unchecked Sendable {
        let drawable: CAMetalDrawable
        let commands: MTLCommandBuffer
    }

    let metal = CAMetalLayer()

    func resize(to size: CGSize, handsOver: Bool? = nil) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if metal.drawableSize != size { metal.drawableSize = size }
        if let handsOver, metal.presentsWithTransaction != handsOver { metal.presentsWithTransaction = handsOver }
        CATransaction.commit()
    }

    func frame(of sheets: [PeelDrawing], surround: PeelSurround, area: CGRect, scale: CGFloat, handsOver: Bool, renderer: PeelRenderer) -> Frame? {
        resize(to: CGSize(width: area.width * scale, height: area.height * scale), handsOver: handsOver)
        guard let drawable = metal.nextDrawable(), let commands = renderer.queue.makeCommandBuffer() else { return nil }
        renderer.draw(sheets, surround: surround, area: area, into: drawable.texture, with: commands)
        return Frame(drawable: drawable, commands: commands)
    }
}
