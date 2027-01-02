import AppKit

/// A clear window that takes every press where a click just took a control away, for as long as a second click would make it a
/// double click. That click would go to what was under the control.
@MainActor
final class SecondClickPanel: NSPanel {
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
        panel.leave(after: NSEvent.doubleClickInterval)
    }

    /// Stays until the button is up, so the rest of a press it took comes to it.
    private func leave(after seconds: TimeInterval) {
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) {
            if LiveInkTap.isButtonDown { self.leave(after: 0.05) } else { self.orderOut(nil) }
        }
    }

    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}
