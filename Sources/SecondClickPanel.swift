import AppKit

/// A clear window that takes every press where a click just took a control away, for as long as a second click would make it a
/// double click. That click would go to what was under the control.
@MainActor
final class SecondClickPanel: NSPanel {
    /// However long the button seems to be down, it goes after this many seconds, or it would keep a place on the screen from the app there.
    private static let longest: TimeInterval = 5

    /// `frame` is on the screen, and `window` the one the control was in.
    static func stand(at frame: CGRect, over window: NSWindow) {
        let panel = SecondClickPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.animationBehavior = .none
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        // Once this has been set, the window takes presses on its clear pixels too.
        panel.ignoresMouseEvents = false
        panel.setAccessibilityElement(false)
        panel.level = window.level
        panel.collectionBehavior = window.collectionBehavior
        panel.orderFrontRegardless()
        panel.passOverInWindowScreenshots()
        panel.leave(after: NSEvent.doubleClickInterval, atLatest: ProcessInfo.processInfo.systemUptime + longest)
    }

    /// Stays until the button is up, so the rest of a press it took comes to it. Its timer runs while a menu is open too.
    private func leave(after seconds: TimeInterval, atLatest end: TimeInterval) {
        let timer = Timer(timeInterval: seconds, repeats: false) { _ in
            MainActor.assumeIsolated {
                let isHeld = LiveInkTap.isButtonDown && ProcessInfo.processInfo.systemUptime < end
                if isHeld { self.leave(after: 0.05, atLatest: end) } else { self.orderOut(nil) }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
    }

    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}
