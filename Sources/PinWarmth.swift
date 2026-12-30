import QuartzCore

/// Readies the pins' glass for a change the pointer may soon make. After a second's rest the GPU idles and the
/// spare pictures are gone, and the next drawing on show would hold the main thread for a frame.
@MainActor
final class PinWarmth {
    static let every: TimeInterval = 0.5
    /// How long a pointer that rests on a pin keeps the glass ready.
    static let longest: TimeInterval = 30

    /// Draws the glass once without showing it or waiting.
    private let draw: () -> Void
    private(set) var drawnAt: CFTimeInterval = -.infinity
    private var movedAt: CFTimeInterval = -.infinity
    private var timer: Timer?

    var isKept: Bool { timer != nil }

    /// Whether the pointer is on a pin, which a press would change.
    var isOnPin = false {
        didSet {
            guard isOnPin != oldValue else { return }
            if isOnPin { pointerMoved() } else { letGo() }
        }
    }

    init(draw: @escaping () -> Void) { self.draw = draw }

    func pointerMoved() {
        movedAt = CACurrentMediaTime()
        ready()
        if isOnPin, timer == nil { keep() }
    }

    private func keep() {
        let timer = Timer(timeInterval: Self.every, repeats: true) { [weak self] timer in
            guard self != nil else { return timer.invalidate() }
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func tick() {
        if CACurrentMediaTime() - movedAt < Self.longest { ready() } else { letGo() }
    }

    private func ready() {
        let now = CACurrentMediaTime()
        // A timer can fire a little early against the last drawing.
        guard now - drawnAt >= Self.every * 0.9 else { return }
        drawnAt = now
        draw()
    }

    private func letGo() {
        timer?.invalidate()
        timer = nil
    }
}
