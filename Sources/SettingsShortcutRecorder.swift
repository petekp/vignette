import AppKit
import SwiftUI

/// The box a key combination is typed into, for `ShortcutSetting`.
struct ShortcutRecorder: NSViewRepresentable {
    let text: String
    /// Starts listening as the view appears, for a recorder the user just asked for.
    var recordNow = false
    /// Why the last press can't be the shortcut, or nil once there is nothing to explain.
    var onRefusal: (String?) -> Void = { _ in }
    let onCommit: (String) -> Void

    func makeNSView(context: Context) -> ShortcutRecorderView {
        let view = ShortcutRecorderView()
        view.recordOnWindow = recordNow
        return view
    }

    func updateNSView(_ view: ShortcutRecorderView, context: Context) {
        view.text = text
        view.onCommit = onCommit
        view.onRefusal = onRefusal
    }
}

/// An NSView because the press has to be caught before anything else sees it: a combination with
/// ⌘ arrives as a key equivalent, which the main menu would take (⌘W closes the window) and which
/// SwiftUI's key handling never reports at all.
final class ShortcutRecorderView: NSView {
    var text = "" { didSet { if text != oldValue { needsDisplay = true } } }
    var onCommit: (String) -> Void = { _ in }
    var onRefusal: (String?) -> Void = { _ in }
    var recordOnWindow = false

    private var recording = false { didSet { needsDisplay = true } }
    private var refused = false
    private var outsideClick: Any?

    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    isolated deinit {
        if let outsideClick { NSEvent.removeMonitor(outsideClick) }
    }

    override func draw(_ dirtyRect: NSRect) {
        let box = bounds.insetBy(dx: 1, dy: 1)
        let path = NSBezierPath(roundedRect: box, xRadius: 6, yRadius: 6)
        NSColor.textBackgroundColor.setFill()
        path.fill()
        path.lineWidth = recording ? 2 : 1
        (recording ? NSColor.controlAccentColor : NSColor.separatorColor).setStroke()
        path.stroke()
        let shown = recording ? "Type a shortcut…" : text
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        style.lineBreakMode = .byTruncatingTail
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: NSFont.systemFontSize),
            .foregroundColor: recording ? NSColor.secondaryLabelColor : NSColor.labelColor,
            .paragraphStyle: style,
        ]
        let height = (shown as NSString).size(withAttributes: attributes).height
        (shown as NSString).draw(in: NSRect(x: box.minX, y: box.midY - height / 2, width: box.width, height: height),
                                 withAttributes: attributes)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        // Setup's pages stay in its window, hidden, where a recorder must not take the keys.
        guard recordOnWindow, let window, !isHiddenOrHasHiddenAncestor else { return }
        recordOnWindow = false
        window.makeFirstResponder(self)
        begin()
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        begin()
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard recording else { return false }
        take(event)
        return true
    }

    override func keyDown(with event: NSEvent) {
        guard recording else { return super.keyDown(with: event) }
        take(event)
    }

    override func resignFirstResponder() -> Bool {
        stop()
        return true
    }

    private func begin() {
        guard !recording else { return }
        recording = true
        // A click on a part of the form that takes no focus leaves this view first responder, so
        // the press itself is what says the user has moved on.
        outsideClick = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
            guard let self, event.window === self.window else { return event }
            if !self.bounds.contains(self.convert(event.locationInWindow, from: nil)) { self.stop() }
            return event
        }
    }

    private func stop() {
        recording = false
        if refused { refused = false; onRefusal(nil) }
        if let outsideClick { NSEvent.removeMonitor(outsideClick) }
        outsideClick = nil
    }

    /// Esc keeps the old shortcut; so does a press with no ⌘⌥⌃ or a key no shortcut can name.
    private func take(_ event: NSEvent) {
        if event.keyCode == 53 { stop(); return }
        let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
        guard flags.contains(.command) || flags.contains(.option) || flags.contains(.control),
              let shortcut = HotKeySpec.text(keyCode: UInt32(event.keyCode), modifiers: HotKeySpec.carbonModifiers(flags)) else {
            NSSound.beep()
            stop()
            return
        }
        let modifiers = HotKeySpec.carbonModifiers(flags)
        if let reason = HotKeySpec.refusal(keyCode: UInt32(event.keyCode), modifiers: modifiers)
            ?? Settings.shared.data.liveInkChordChoice.refusal(ofStackShortcut: .key(keyCode: UInt32(event.keyCode), modifiers: modifiers)) {
            NSSound.beep()
            refused = true
            onRefusal(reason)
            return
        }
        stop()
        window?.makeFirstResponder(nil)
        onCommit(shortcut)
    }
}
