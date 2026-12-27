import AppKit

/// The caret moving between the message field and the session control as a search starts and ends. The
/// text view it goes to hides its own caret until this one arrives, or until a key comes. The window server runs the spring.
@MainActor
final class CaretTrip {
    private static let seconds = 0.3
    private static let width: CGFloat = 2
    private let caret = NSView()
    private weak var arrivesIn: NSTextView?
    private var ownColor: NSColor?
    private var arrival: DispatchWorkItem?
    private var duration: Double { Self.seconds * Settings.shared.motionScale }

    init() {
        caret.wantsLayer = true
        caret.layer?.cornerRadius = Self.width / 2
        // The bar's panel widens about its centre while a longer name springs in.
        caret.autoresizingMask = [.minXMargin, .maxXMargin]
    }

    /// Hides the caret of `text`, which a trip will arrive in.
    func hideCaret(of text: NSTextView) {
        end()
        guard duration > 0 else { return }
        arrivesIn = text
        ownColor = text.insertionPointColor
        text.insertionPointColor = .clear
    }

    /// Moves the caret from one line to another, both on the screen, over `view`.
    func go(from start: NSRect, to finish: NSRect, over view: NSView) {
        guard arrivesIn != nil, let window = view.window else { return end() }
        let origin = view.convert(window.convertFromScreen(start), from: nil)
        let place = view.convert(window.convertFromScreen(finish), from: nil)
        caret.frame = NSRect(x: place.minX - Self.width / 2, y: place.minY, width: Self.width, height: place.height)
        view.addSubview(caret)
        caret.effectiveAppearance.performAsCurrentDrawingAppearance {
            caret.layer?.backgroundColor = NSColor.controlAccentColor.cgColor
        }
        let spring = CASpringAnimation(perceptualDuration: duration, bounce: 0)
        spring.keyPath = "position"
        spring.isAdditive = true
        spring.fromValue = NSPoint(x: origin.minX - place.minX, y: origin.midY - place.midY)
        spring.toValue = NSPoint.zero
        spring.duration = spring.settlingDuration
        caret.layer?.add(spring, forKey: nil)
        let arrival = DispatchWorkItem { [weak self] in self?.end() }
        self.arrival = arrival
        DispatchQueue.main.asyncAfter(deadline: .now() + duration, execute: arrival)
    }

    func end() {
        arrival?.cancel()
        arrival = nil
        caret.layer?.removeAllAnimations()
        caret.removeFromSuperview()
        if let ownColor { arrivesIn?.insertionPointColor = ownColor }
        ownColor = nil
        arrivesIn = nil
    }
}
