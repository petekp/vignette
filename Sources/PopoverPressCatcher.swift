import AppKit

/// Stands behind a popover that is still, clear and exactly as large as its body, and hands it a press that came there with no
/// move of the pointer before it, as from Voice Control or a tablet. The popover still ignores the mouse then
/// (`PopoverPanel.passesPresses`), and the press would go to what is under it.
@MainActor
final class PopoverPressCatcher: NSPanel {
    private static let handedOn: NSEvent.EventTypeMask = [.leftMouseDown, .leftMouseDragged, .leftMouseUp, .rightMouseDown, .rightMouseDragged,
                                                         .rightMouseUp, .otherMouseDown, .otherMouseDragged, .otherMouseUp]

    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        animationBehavior = .none
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        // Once this has been set, the window takes presses on its clear pixels too.
        ignoresMouseEvents = false
        setAccessibilityElement(false)
    }

    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    func stand(behind popover: PopoverPanel) {
        guard let body = popover.bodyOnScreen else { return }
        if frame != body { setFrame(body, display: false) }
        if level != popover.level { level = popover.level }
        guard parent !== popover || !isVisible else { return }
        collectionBehavior = popover.collectionBehavior
        popover.addChildWindow(self, ordered: .below)
        passOverInWindowScreenshots()
    }

    func leave() {
        parent?.removeChildWindow(self)
        orderOut(nil)
    }

    override func sendEvent(_ event: NSEvent) {
        guard let popover = parent as? PopoverPanel, Self.handedOn.contains(.init(type: event.type)) else { return super.sendEvent(event) }
        let point = popover.convertPoint(fromScreen: convertPoint(toScreen: event.locationInWindow))
        guard let handed = NSEvent.mouseEvent(with: event.type, location: point, modifierFlags: event.modifierFlags, timestamp: event.timestamp,
                                              windowNumber: popover.windowNumber, context: nil, eventNumber: event.eventNumber,
                                              clickCount: event.clickCount, pressure: event.pressure) else { return }
        NSApp.postEvent(handed, atStart: true)
    }
}
