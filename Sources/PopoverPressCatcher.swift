import AppKit

/// Stands behind a popover that is still, clear and exactly as large as its body, and hands it a press that came there with no
/// move of the pointer before it, as from Voice Control or a tablet. The popover still ignores the mouse then
/// (`PopoverPanel.passesPresses`), and the press would go to what is under it.
@MainActor
final class PopoverPressCatcher: NSPanel {
    private static let pressed: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
    private static let dragged: NSEvent.EventTypeMask = [.leftMouseDragged, .rightMouseDragged, .otherMouseDragged]
    private static let released: NSEvent.EventTypeMask = [.leftMouseUp, .rightMouseUp, .otherMouseUp]
    /// The press so far. A button and a field read the rest of a press from the app's queue, so they get all of it at once.
    private var press: [NSEvent] = []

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
        let view = DragWatchingView()
        view.dragMoved = { [weak self] in self?.popover?.passDragOnClearPart() }
        view.addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
        contentView = view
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

    override func mouseEntered(with event: NSEvent) { popover?.passMouseOnClearPart() }
    override func mouseMoved(with event: NSEvent) { popover?.passMouseOnClearPart() }

    private var popover: PopoverPanel? { parent as? PopoverPanel }

    override func sendEvent(_ event: NSEvent) {
        let kind = NSEvent.EventTypeMask(type: event.type), isReleased = Self.released.contains(kind)
        guard isReleased || Self.pressed.union(Self.dragged).contains(kind) else { return super.sendEvent(event) }
        if Self.pressed.contains(kind) || popover == nil { press = [] }
        if let handed = event.handed(to: popover) { press.append(handed) }
        guard isReleased else { return }
        // Each goes in front of the last, and all of them in front of what is typed next.
        press.reversed().forEach { NSApp.postEvent($0, atStart: true) }
        press = []
        popover?.passMouseOnClearPart()
    }

    override func scrollWheel(with event: NSEvent) {
        guard let popover else { return }
        let point = popover.convertPoint(fromScreen: convertPoint(toScreen: event.locationInWindow))
        popover.contentView?.hitTest(point)?.scrollWheel(with: event)
    }
}

/// Says when words or a file are dragged over it, and takes nothing. No event monitor hears a drag out of one of Vignette's own fields.
@MainActor
class DragWatchingView: NSView {
    var dragMoved: () -> Void = {}

    override init(frame: NSRect) {
        super.init(frame: frame)
        registerForDraggedTypes([.string, .rtf, .html, .URL, .fileURL])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation { draggingUpdated(sender) }
    override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation {
        dragMoved()
        return []
    }
}

private extension NSEvent {
    /// The same press in `other`, at the same place on the screen.
    func handed(to other: NSWindow?) -> NSEvent? {
        guard let window, let other else { return nil }
        return NSEvent.mouseEvent(with: type, location: other.convertPoint(fromScreen: window.convertPoint(toScreen: locationInWindow)),
                                  modifierFlags: modifierFlags, timestamp: timestamp, windowNumber: other.windowNumber, context: nil,
                                  eventNumber: eventNumber, clickCount: clickCount, pressure: pressure)
    }
}
