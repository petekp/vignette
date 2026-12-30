import AppKit

/// The next comment field, made while none opens, and shown out of sight once the held chord shows its cursor: the first
/// field's fonts and symbols take 10 ms, and AppKit takes 20 ms to show a popover, which would hold up the pin as it lands.
@MainActor
enum NoteAhead {
    typealias Field = (hanging: HangingPopover, content: NoteContent)

    private static var ready: Field?
    private static let refill: TimeInterval = 1
    private static var showing: Timer?
    /// The soonest into a hold that the field is shown, so a chord on its way to a shortcut, or to a quick press, makes no window.
    static let earliest: TimeInterval = 0.15

    static func makeReady() {
        if ready == nil { ready = make() }
        _ = LiveNotePopover.sessionList
    }

    private static func make() -> Field {
        let field = (hanging: HangingPopover(alpha: 0), content: NoteContent())
        let controller = NSViewController()
        controller.view = field.content
        field.hanging.popover.contentViewController = controller
        field.hanging.popover.animates = false
        field.hanging.popover.contentSize = field.content.layOut()
        return field
    }

    /// The field made ahead, or a new one. The next follows once this one has opened.
    static func take() -> Field {
        defer { DispatchQueue.main.asyncAfter(deadline: .now() + refill) { makeReady() } }
        let field = ready ?? make()
        ready = nil
        field.content.field.refusesFirstResponder = false
        return field
    }

    /// Shows the field after `wait`, or in the next turn, over the middle of the `host` there is then, out of sight and
    /// passing the pointer through. A popover takes the keys as it shows when a view in it accepts them, so its field
    /// accepts none until it is taken.
    static func show(after wait: TimeInterval, over host: @escaping @MainActor () -> NSView?) {
        showing?.invalidate()
        showing = Timer.scheduledTimer(withTimeInterval: max(0, wait), repeats: false) { _ in
            MainActor.assumeIsolated {
                guard let ready, let host = host() else { return }
                ready.content.field.refusesFirstResponder = true
                ready.hanging.showOutOfSight(over: host)
            }
        }
    }

    static func hide() {
        showing?.invalidate()
        ready?.hanging.popover.close()
    }
}
