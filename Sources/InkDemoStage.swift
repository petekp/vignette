import AppKit

/// The small Mac's screen the demo plays on: its pins are lit from the demo's arrow, not the person's pointer, and drawn
/// at the demo's half size.
final class InkDemoStage: SetupInkStage, GelStage {
    /// The tip of the demo's arrow, in this view's points, while it shows.
    var pointerOnStage: CGPoint?
    var pinScale: CGFloat { InkDemoPlayer.pinScale }
}
