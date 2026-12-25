import AppKit
import SwiftUI

/// Where live ink's marks are drawn over a page or the demo's screen: a view in its points, y down,
/// holding the marks layer live ink draws with. It takes no presses.
final class SetupInkStage: NSView {
    let marks: LiveMarksLayer
    /// Runs each display refresh while `isRunning`, with the time that refresh will show, on the ink's
    /// own clock, so the hand moves just before the ink is drawn.
    var onFrame: ((CFTimeInterval) -> Void)?
    var isRunning = false { didSet { if isRunning != oldValue { runClock() } } }
    /// Runs after the view joins a window or leaves one.
    var movedToWindow: (() -> Void)?

    init() {
        marks = LiveMarksLayer(scale: NSScreen.main?.backingScaleFactor ?? 2)
        super.init(frame: .zero)
        wantsLayer = true
        layer?.addSublayer(marks)
        marks.host = self
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    /// This view's frame, in global top-left points.
    var globalFrame: CGRect? {
        guard let window else { return nil }
        return StateReport.flipped(window.convertToScreen(convert(bounds, to: nil)))
    }

    /// The marks drawn over a page are the agent's light on a dark window.
    var isDark: Bool { effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        runClock()
        movedToWindow?()
    }

    private func runClock() {
        let runs = isRunning && window != nil
        InkClock.shared.onTick(self, runs ? { [weak self] in self?.onFrame?($0) } : nil)
    }
}

/// The stage, laid over a page.
struct SetupInkCanvas: NSViewRepresentable {
    let stage: SetupInkStage

    func makeNSView(context: Context) -> SetupInkStage { stage }
    func updateNSView(_ nsView: SetupInkStage, context: Context) {}
}

extension View {
    /// Lays `stage` over this page.
    func inkStage(_ stage: SetupInkStage) -> some View {
        overlay { SetupInkCanvas(stage: stage).allowsHitTesting(false) }
    }
}
