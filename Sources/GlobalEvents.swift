import AppKit

/// The only code that adds global monitors to macOS. Everything else asks here to hear what happens in other apps.
///
/// After some orders of adding and removing global monitors that share events, macOS gives the app no more of those
/// events, to new monitors for them either, until it is started again (`docs/rules/global-events.md`). So Vignette
/// holds two monitors that share none:
///
/// - one for presses, releases and modifier keys, always on, since a lost release would leave a key or a button held;
/// - one for whatever else is wanted now, made again when that changes and gone when nothing wants it.
@MainActor
final class GlobalEvents {
    static let shared = GlobalEvents()

    private final class Watch {
        let events: NSEvent.EventTypeMask
        let handler: (NSEvent) -> Void

        init(events: NSEvent.EventTypeMask, handler: @escaping (NSEvent) -> Void) {
            self.events = events
            self.handler = handler
        }
    }

    private static let alwaysHeard: NSEvent.EventTypeMask = [
        .leftMouseDown, .leftMouseUp, .rightMouseDown, .rightMouseUp, .otherMouseDown, .otherMouseUp, .flagsChanged,
    ]
    private var watches: [Watch] = []
    private var standing: Any?
    private var changing: Any?
    private var changingEvents: NSEvent.EventTypeMask = []

    private init() {
        // macOS gives a monitor made before the app its window server connection, and closes it, windows and all, with the monitor.
        _ = NSApplication.shared
        standing = monitor(Self.alwaysHeard)
    }

    /// As `NSEvent.addGlobalMonitorForEvents`. The answer goes to `remove`.
    func add(matching events: NSEvent.EventTypeMask, handler: @escaping (NSEvent) -> Void) -> Any {
        let watch = Watch(events: events, handler: handler)
        watches.append(watch)
        update()
        return watch
    }

    /// Ends what `add` answered, or a local monitor of `NSEvent`, so a caller may keep both in one list.
    func remove(_ monitor: Any) {
        guard let watch = monitor as? Watch else { return NSEvent.removeMonitor(monitor) }
        watches.removeAll { $0 === watch }
        update()
    }

    /// Makes both monitors again. Callers keep what they have.
    func remake() {
        for monitor in [changing, standing] { monitor.map(NSEvent.removeMonitor) }
        changing = nil
        changingEvents = []
        standing = monitor(Self.alwaysHeard)
        update()
    }

    private func update() {
        let wanted = watches.reduce(into: NSEvent.EventTypeMask()) { $0.formUnion($1.events) }.subtracting(Self.alwaysHeard)
        guard wanted != changingEvents else { return }
        changing.map(NSEvent.removeMonitor)
        changing = wanted.isEmpty ? nil : monitor(wanted)
        changingEvents = wanted
    }

    private func monitor(_ events: NSEvent.EventTypeMask) -> Any? {
        NSEvent.addGlobalMonitorForEvents(matching: events) { [weak self] event in
            MainActor.assumeIsolated { self?.pass(event) }
        }
    }

    /// A watch that an earlier one removed while this event was passed on does not hear it.
    func pass(_ event: NSEvent) {
        let kind = NSEvent.EventTypeMask(type: event.type)
        for watch in watches where watch.events.contains(kind) && watches.contains(where: { $0 === watch }) {
            watch.handler(event)
        }
    }
}
