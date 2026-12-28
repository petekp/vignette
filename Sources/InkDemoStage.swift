import AppKit

/// The small Mac's screen the demo plays on: its pins are lit from the demo's arrow, not the person's pointer, and drawn
/// at the demo's half size.
final class InkDemoStage: SetupInkStage, GelStage {
    /// Where the light over the demo's arrow hangs, in this view's points, while the arrow shows.
    var lampOnStage: CGPoint? { lamp?.place }
    private var lamp: InkLamp?
    private var steppedAt: CFTimeInterval = 0

    /// Moves the light toward `tip`, the arrow's, or puts it out with nil.
    func light(from tip: CGPoint?) {
        let now = CACurrentMediaTime(), ui = Settings.shared.data.ui
        defer { steppedAt = now }
        guard let tip else { return lamp = nil }
        var next = lamp ?? InkLamp(at: tip)
        _ = next.follow(tip, for: now - steppedAt, lag: Settings.shared.motionScale * ui.inkGelLightLag, sway: ui.inkGelLightSway)
        lamp = next
    }
    var pinScale: CGFloat { InkDemoPlayer.pinScale }
}
