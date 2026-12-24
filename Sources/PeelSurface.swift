import AppKit
import SwiftUI

/// The window sheets are drawn in: over the stack, over nothing else's clicks, and as large as the
/// stack's screen, so a sheet ends at that screen's edge. Its Metal layer covers only the part the
/// sheets need. `PeelPlayer` draws the frames.
@MainActor
final class PeelSurface {
    private static let refreshes = LinkThread(name: "\(Identity.bundleID).peel.refreshes")

    let chrome = PeelChrome()
    /// The frames of the run of sheets now on screen, or of the last one.
    private(set) var frames = PeelFrames(isOver: true)
    private let panel: NSPanel
    private let player: PeelPlayer
    private let hosting: NSView
    private var screen = CGRect.zero
    private var scale: CGFloat = 1
    /// The part of the screen the layer covers, from the screen's top left, y down.
    private(set) var area = CGRect.zero
    /// Changes given to the player that the stack has not made yet.
    private var changesUnderWay = 0
    /// A change of the stack waits for its frame to reach the screen.
    var isHandingOver: Bool { changesUnderWay > 0 }
    /// The refresh the last frame was drawn for.
    var drawn: TimeInterval { player.drawn }

    init() {
        let shown = Shown()
        player = PeelPlayer { shown.surface?.show($0) }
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
        player.metal.isHidden = true
        player.metal.zPosition = -1
        player.metal.actions = Dictionary(uniqueKeysWithValues: ["position", "bounds", "hidden", "contents", "contentsScale"].map { ($0, NSNull()) })
        view.layer?.addSublayer(player.metal)
        hosting = NSHostingView(rootView: PeelChromeView(chrome: chrome))
        hosting.autoresizingMask = [.width, .height]
        view.addSubview(hosting)
        panel.contentView = view
        shown.surface = self
    }

    /// The surface the player's frames go to, which exists only once the player does.
    @MainActor private final class Shown { weak var surface: PeelSurface? }

    /// Asks for a frame at each refresh of `screen`, without the main thread.
    func clock(on screen: @escaping @MainActor () -> NSScreen?) -> ScreenLink {
        ScreenLink(player, #selector(PeelPlayer.refresh), fullRate: true, thread: Self.refreshes, screen: screen)
    }

    /// Puts the window over `stack`, on its screen.
    func orderIn(over stack: NSWindow, on screen: NSScreen) {
        self.screen = screen.frame
        scale = screen.backingScaleFactor
        player.metal.contentsScale = scale
        if panel.frame != screen.frame { panel.setFrame(screen.frame, display: false) }
        if stack.isVisible { panel.order(.above, relativeTo: stack.windowNumber) }
    }

    /// Counts the frames from here on their own, unless sheets are still in the air.
    func newRun() { if frames.isOver { frames = PeelFrames() } }

    func orderOut() { panel.orderOut(nil) }

    /// Makes the layer reach over `wanted` from its next frame.
    func cover(_ wanted: CGRect) {
        let step: CGFloat = 64
        let whole = CGRect(origin: .zero, size: screen.size)
        let reach = area.isEmpty ? wanted : area.union(wanted)
        let left = floor(reach.minX / step) * step, top = floor(reach.minY / step) * step
        area = CGRect(x: left, y: top, width: ceil(reach.maxX / step) * step - left, height: ceil(reach.maxY / step) * step - top)
            .intersection(whole)
        if area.isNull { area = .zero }
    }

    /// Frames show these sheets from here on. The first of them reaches the screen together with what `changes` do
    /// to the stack.
    func play(_ sheets: PeelSheets, _ materials: [ScreenshotKey: PeelMaterials.Material], surround: PeelSurround, fade: SIMD4<Double>,
              seconds: Double, with changes: [PeelPlayer.Change]) {
        guard area.width > 0, area.height > 0 else { return changes.forEach { $0.make(false) } }
        changesUnderWay += changes.count
        player.play(PeelScene(sheets: sheets, materials: materials, surround: surround, fade: fade, seconds: seconds,
                              area: area, scale: scale, frames: frames), with: changes)
    }

    /// Asks for the frame that will be on screen at `time`, if the clock has not.
    func draw(at time: TimeInterval) { player.draw(at: time) }

    /// The changes no frame has been drawn for, which no frame will make now.
    func takeChanges() -> [PeelPlayer.Change] {
        let changes = player.takeChanges()
        changesUnderWay -= changes.count
        return changes
    }

    /// Puts a frame on screen with what the stack changes, both in the same refresh.
    private func show(_ frame: PeelPlayer.HandOver) {
        changesUnderWay -= frame.changes.count
        let isShown = player.places(frame)
        CATransaction.begin()
        if isShown {
            player.metal.isHidden = false
            player.metal.frame = CGRect(x: frame.area.minX, y: screen.height - frame.area.maxY, width: frame.area.width, height: frame.area.height)
            frame.frame?.drawable.present()
        }
        for change in frame.changes { change.make(isShown) }
        if !frame.changes.isEmpty { hosting.layoutSubtreeIfNeeded() }
        CATransaction.commit()
        // The next frame goes to the screen without the main thread, so this one has to have left it.
        onceSent { [player] in player.handedOver(frame, shown: isShown) }
    }

    /// Runs `body` once Core Animation has sent what this turn of the main thread changed, as its run loop goes to sleep.
    private func onceSent(_ body: @escaping () -> Void) {
        let observer = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity([.beforeWaiting, .exit]).rawValue, false, .max) { _, _ in body() }
        CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
    }

    /// The last sheet is gone: nothing is drawn.
    func clear() {
        player.stop()
        player.metal.isHidden = true
        area = .zero
    }

    /// Lets the layer's drawings go once it has been hidden.
    func releaseMemory() { player.releaseMemory() }
}
