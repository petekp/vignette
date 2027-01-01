import AppKit
import QuartzCore

/// A thread that only runs display links, so what they drive keeps its time while the main thread works.
final class LinkThread: Thread, @unchecked Sendable {
    private let started = DispatchSemaphore(value: 0)
    private var loop: CFRunLoop?

    init(name: String) {
        super.init()
        self.name = name
        qualityOfService = .userInteractive
        start()
        started.wait()
    }

    override func main() {
        loop = CFRunLoopGetCurrent()
        // A run loop with nothing in it returns at once.
        RunLoop.current.add(Port(), forMode: .common)
        started.signal()
        while true { autoreleasepool { _ = RunLoop.current.run(mode: .default, before: .distantFuture) } }
    }

    /// Runs `body` on the thread, in the order asked.
    func perform(_ body: @escaping () -> Void) {
        CFRunLoopPerformBlock(loop, CFRunLoopMode.commonModes.rawValue, body)
        CFRunLoopWakeUp(loop)
    }
}

/// What a display link calls: counts the refresh, then passes it on. Like a link's own target, it is kept until the link is invalidated.
private final class CountedTarget: NSObject {
    private let target: AnyObject
    private let selector: Selector
    private let meter: FrameMeter

    init(_ target: AnyObject, _ selector: Selector, _ meter: FrameMeter) {
        self.target = target
        self.selector = selector
        self.meter = meter
    }

    @objc func refreshed(_ link: CADisplayLink) {
        meter.refreshed(link)
        _ = target.perform(selector, with: link)
    }
}

/// A display link on the main screen, or on the one `screen` names. A display's link stops with the
/// display, so it moves to that screen of the moment whenever the screens change. Its refreshes are counted
/// (`FrameMeter`) from when it starts until it is paused or invalidated.
@MainActor
final class ScreenLink {
    private var link: CADisplayLink?
    private var screensChanged: Any?
    private weak var target: AnyObject?
    private let selector: Selector
    private let screen: @MainActor () -> NSScreen?
    private let fullRate: Bool
    private let thread: LinkThread?
    private let meter: FrameMeter

    var isPaused = false {
        didSet {
            link?.isPaused = isPaused
            if isPaused != oldValue { meter.rest() }
        }
    }

    /// How often it calls, which it keeps on another screen. Without effect with `fullRate`.
    var rate = CAFrameRateRange.default {
        didSet { if !fullRate { link?.preferredFrameRateRange = rate } }
    }

    /// Calls `selector` on `target` with the `CADisplayLink` at each refresh, until `invalidate`.
    /// With `fullRate` a display that varies its rate is asked for its highest. With `thread` it calls
    /// there, and once more at most after `invalidate`. The log names the count `name`, or the target's type.
    init(_ target: AnyObject, _ selector: Selector, name: String? = nil, fullRate: Bool = false, thread: LinkThread? = nil,
         screen: @escaping @MainActor () -> NSScreen? = { NSScreen.main ?? NSScreen.screens.first }) {
        self.target = target
        self.selector = selector
        self.fullRate = fullRate
        self.thread = thread
        self.screen = screen
        meter = FrameMeter(name ?? String(describing: type(of: target)), by: .refresh)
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
        detach()
        if let screensChanged { NotificationCenter.default.removeObserver(screensChanged) }
        screensChanged = nil
    }

    private func detach() {
        guard let link else { return }
        self.link = nil
        meter.rest()
        guard let thread else { return link.invalidate() }
        link.isPaused = true
        // After the turn that adds it.
        thread.perform { link.invalidate() }
    }

    private func attach() {
        detach()
        let screen = screen()
        link = screen.flatMap { screen in
            target.map { screen.displayLink(target: CountedTarget($0, selector, meter), selector: #selector(CountedTarget.refreshed)) }
        }
        if let screen { meter.use(screenRate: screen.maximumFramesPerSecond) }
        if fullRate, let screen {
            let most = Float(screen.maximumFramesPerSecond)
            link?.preferredFrameRateRange = CAFrameRateRange(minimum: most, maximum: most, preferred: most)
        } else {
            link?.preferredFrameRateRange = rate
        }
        link?.isPaused = isPaused
        guard let link else { return }
        if let thread { thread.perform { link.add(to: .current, forMode: .common) } } else { link.add(to: .main, forMode: .common) }
    }
}
