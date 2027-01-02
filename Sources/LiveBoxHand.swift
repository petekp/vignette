import AppKit

/// The unsent live comments' boxes under the person's hand: the one selected, the one being dragged, and how each one moves.
/// `LiveInk+Box.swift` drives it.
@MainActor
final class LiveBoxHand {
    struct Drag {
        let id: Mark.ID
        let drag: LiveBoxDrag
        /// The box's own place as the drag began. It is drawn elsewhere while it is shown at an edge (`LiveInk.showAtEdge`).
        let from: Pin.Place
        /// Where the points of `drag` are counted from.
        let origin: CGPoint
        /// The press moved far enough to be a drag.
        var isMoving = false
        /// Since when the button is up with no release heard.
        var buttonUpSince: CFTimeInterval?

        var movesAll: Bool { if case .side = drag.part { false } else { true } }
    }

    /// How long after the button a release may come.
    static let releaseIsLate: CFTimeInterval = 0.3
    /// How long after macOS refused the tap it is asked again.
    static let tapRetry: CFTimeInterval = 1

    var tap: LiveBoxTap?
    /// Since when the button is up while the tap still holds a press that drags nothing.
    var buttonUpSince: CFTimeInterval?
    /// Where the pointer last was over other apps' windows. macOS's own answer stays where a press the tap took began, until the next move.
    var pointer: CGPoint?
    /// What macOS says of the pointer as a press the tap took ends, which is wrong until the next move.
    var pointerAtRelease: CGPoint?
    /// Looks where the pointer is, in between the moves macOS tells of.
    var pointerLook: Timer?
    /// When macOS last refused the tap, or was last found not to trust the app. Presses go to the app meanwhile.
    var tapRefusedAt: CFTimeInterval?
    var startTap: (@escaping (LiveBoxTap.Input) -> Void) -> LiveBoxTap? = { LiveBoxTap.start(taking: $0) }
    var isTrusted = { ModifierTap.trusted(prompt: false) }
    var watch = LiveBoxTap.Watch()
    /// The open comment whose box takes the arrow keys. Its field has the keys.
    var selected: Mark.ID?
    var selectedAt: CFTimeInterval = 0
    var drag: Drag?
    var hovered: (id: Mark.ID, part: LiveBox.Part)?
    /// What the pointer was over, had nothing been in front of it, when the window list was last read for it.
    var looked: (id: Mark.ID, part: LiveBox.Part)?
    var lookedAt: CFTimeInterval = 0
    var motions: [Mark.ID: LiveBoxMotion] = [:]
    /// Where the person put each box, in points from the top left of its window, which may have closed since.
    var put: [Mark.ID: (place: Pin.Place, window: CGWindowID)] = [:]
    /// The pins whose window closed, which stay where they are.
    var stranded: Set<Mark.ID> = []
    /// The arrow keys that make one step of Undo.
    var arrows: (id: Mark.ID, last: CFTimeInterval)?
    /// What waits for the button to come up.
    var afterDrag: [() -> Void] = []
    /// The boxes moved since their picture was taken, and what takes it again once they rest.
    private var moved: [Mark.ID] = []
    private var pictureTimer: Timer?
    var lastTick: CFTimeInterval?
    var keys: Any?
    var pointerWatch: [Any] = []
    var showsResize = false
    let meter = FrameMeter("live-box", by: .refresh)

    /// Whether to ask macOS for the tap now. The person may allow Accessibility after it was refused.
    func mayAskForTap(at now: CFTimeInterval) -> Bool {
        guard let refused = tapRefusedAt else { return true }
        guard now - refused >= Self.tapRetry else { return false }
        tapRefusedAt = now
        return isTrusted()
    }

    func pictureDue(for id: Mark.ID, take: @escaping @MainActor @Sendable () -> Void) {
        if !moved.contains(id) { moved.append(id) }
        pictureTimer?.invalidate()
        pictureTimer = Timer.scheduledTimer(withTimeInterval: 0.3, repeats: false) { _ in MainActor.assumeIsolated(take) }
    }

    var hasPicturesDue: Bool { !moved.isEmpty }

    func takePicturesDue() -> [Mark.ID] {
        pictureTimer?.invalidate()
        pictureTimer = nil
        defer { moved = [] }
        return moved
    }
}
