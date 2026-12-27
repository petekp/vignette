import AppKit

/// The small Mac's screen the demo plays on: its pins are lit from the demo's arrow, not the person's pointer, and drawn
/// at the demo's half size.
final class InkDemoStage: SetupInkStage, GelStage {
    /// The tip of the demo's arrow, in this view's points, while it shows.
    var pointerOnStage: CGPoint?
    var pinScale: CGFloat { InkDemoPlayer.pinScale }

    override init() {
        super.init()
        // The demo shows one pin at a time, and each loop shows the same pins again.
        marks.sparePins = 1
    }

    required init?(coder: NSCoder) { fatalError("not used") }
}
