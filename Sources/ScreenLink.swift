import AppKit
import QuartzCore

/// A display link on the main screen, or on the one `screen` names. A display's link stops with the
/// display, so it moves to that screen of the moment whenever the screens change.
@MainActor
final class ScreenLink {
    private var link: CADisplayLink?
    private var screensChanged: Any?
    private weak var target: AnyObject?
    private let selector: Selector
    private let screen: @MainActor () -> NSScreen?
    private let fullRate: Bool

    var isPaused = false {
        didSet { link?.isPaused = isPaused }
    }

    /// Calls `selector` on `target` with the `CADisplayLink` at each refresh, until `invalidate`.
    /// With `fullRate` a display that varies its rate is asked for its highest.
    init(_ target: AnyObject, _ selector: Selector, fullRate: Bool = false,
         screen: @escaping @MainActor () -> NSScreen? = { NSScreen.main ?? NSScreen.screens.first }) {
        self.target = target
        self.selector = selector
        self.fullRate = fullRate
        self.screen = screen
        attach()
        screensChanged = NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                                                object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.attach() }
        }
    }

    isolated deinit {
        invalidate()
    }

    func invalidate() {
        link?.invalidate()
        link = nil
        if let screensChanged { NotificationCenter.default.removeObserver(screensChanged) }
        screensChanged = nil
    }

    private func attach() {
        link?.invalidate()
        let screen = screen()
        link = screen.flatMap { screen in target.map { screen.displayLink(target: $0, selector: selector) } }
        if fullRate, let screen {
            let most = Float(screen.maximumFramesPerSecond)
            link?.preferredFrameRateRange = CAFrameRateRange(minimum: most, maximum: most, preferred: most)
        }
        link?.isPaused = isPaused
        link?.add(to: .main, forMode: .common)
    }
}
