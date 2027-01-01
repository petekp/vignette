import AppKit

/// The next comment field, made while none opens, and shown out of sight once the held chord shows its cursor: the first
/// field's fonts and symbols take 10 ms, and its panel's glass 10 ms more, which would hold up the pin as it lands.
@MainActor
enum NoteAhead {
    typealias Field = (hanging: HangingPopover, content: NoteContent)

    private static var ready: Field?
    private static let refill: TimeInterval = 1
    private static var refilling: Timer?
    private static weak var taken: HangingPopover?
    /// The popover of the comment that closed last, while it shrinks back into its marker.
    private static weak var leaving: HangingPopover?
    private static var showing: Timer?
    /// The soonest into a hold that the field is shown, so a chord on its way to a shortcut, or to a quick press, makes no window.
    static let earliest: TimeInterval = 0.15
    /// What the last comment opened with, which the next most often opens with too. AppKit ends and starts the editing of a
    /// field whose prompt changes, and draws a changed name again, which take milliseconds.
    private static var last: NoteContent.Start?

    static func makeReady() {
        if ready == nil { ready = make() }
        _ = LiveNotePopover.sessionList
    }

    /// Making a field takes longer than a refresh may, so it waits while the person types.
    static func waitForTyping() {
        guard let refilling, refilling.isValid else { return }
        refilling.fireDate = Date(timeIntervalSinceNow: refill)
    }

    private static func make() -> Field {
        let field = (hanging: HangingPopover(), content: NoteContent())
        if let last { field.content.start = last }
        field.hanging.content = field.content
        field.hanging.resize(to: field.content.layOut())
        return field
    }

    private static func refillLater() {
        refilling?.invalidate()
        refilling = Timer.scheduledTimer(withTimeInterval: refill, repeats: false) { _ in
            MainActor.assumeIsolated { taken?.isSliding == true ? refillLater() : makeReady() }
        }
    }

    static func left(_ hanging: HangingPopover) { leaving = hanging }

    /// The field that is still closing at `place`, which turns round there, since a new one would grow beside it.
    private static func takenBack(at place: PopoverPlace) -> Field? {
        guard let hanging = leaving, let content = hanging.content as? NoteContent, hanging.isClosing(at: place) else { return nil }
        leaving = nil
        hanging.goOn()
        content.showsKeys(true, duration: 0)
        content.showsListening(false, duration: 0)
        return (hanging, content)
    }

    /// The field for a comment at `place`: one still closing there, the one made ahead, or a new one. The next follows once this
    /// one has opened and is not sliding, and no key was typed in it for `refill`.
    static func take(at place: PopoverPlace) -> Field {
        defer { refillLater() }
        let back = takenBack(at: place), field = back ?? ready ?? make()
        if back == nil { ready = nil }
        taken = field.hanging
        field.hanging.panel.takesKeys = true
        return field
    }

    /// Shows the field after `wait`, or in the next turn, over the middle of the `host` there is then, out of sight and
    /// passing the pointer through. It may have the keys only once it is taken.
    static func show(after wait: TimeInterval, over host: @escaping @MainActor () -> NSView?) {
        showing?.invalidate()
        showing = Timer.scheduledTimer(withTimeInterval: max(0, wait), repeats: false) { _ in
            MainActor.assumeIsolated {
                guard let ready, let host = host() else { return }
                ready.hanging.showOutOfSight(over: host)
                ready.content.focusField()
            }
        }
    }

    static func opened(_ content: NoteContent) { last = content.start }

    static func hide() {
        showing?.invalidate()
        ready?.hanging.takeDown()
    }
}
