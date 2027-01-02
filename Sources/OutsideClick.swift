import AppKit

/// A global mouse monitor that fires only for clicks outside every window of this app. Global
/// monitors also report clicks on this app's own floating windows, so the topmost window under the
/// cursor is checked before the handler runs.
///
/// One instance holds one watch, and the token never leaves this file: the stack and the
/// annotator each own one and say only when to start and stop.
@MainActor
final class OutsideClick {
    private var monitor: Any?
    /// What each watch that is on does at a press outside.
    private static var handlers: [ObjectIdentifier: () -> Void] = [:]

    /// The person goes to another app's window without a press that a watch hears, as by a row of Vignette's own menu. macOS 15
    /// does not report a press on Vignette's menu bar icon to it, and macOS 27 does.
    static func leave() {
        for handler in Array(handlers.values) { handler() }
    }

    /// Starts watching, replacing whatever this holder was watching.
    ///
    /// `settling` ignores clicks for that long after this call. The check below asks the window
    /// server which window is under the cursor, and a window ordered in a moment ago is not in that
    /// answer yet, so a press on it reads as a press on whatever was behind it. A caller that starts
    /// watching in the same turn as it orders its window in has to wait out that gap.
    func start(settling: TimeInterval = 0, _ handler: @escaping () -> Void) {
        stop()
        let watching = Date().addingTimeInterval(settling)
        Self.handlers[ObjectIdentifier(self)] = handler
        monitor = GlobalEvents.shared.add(matching: [.leftMouseDown, .rightMouseDown]) { event in
            if Date() < watching { return }
            let number = NSWindow.windowNumber(at: NSEvent.mouseLocation, belowWindowWithWindowNumber: 0)
            if NSApp.window(withWindowNumber: number) != nil { return }
            TypingKeeper.shared.pressedOutside(event, onWindow: number)
            if Self.leadsAway(event.type, holding: event.modifierFlags, onLevel: Self.level(of: number)) {
                FocusReturn.shared.windowPressed()
            }
            handler()
        }
    }

    /// Whether macOS brings the pressed window's app forward, and the person means to go there. The desktop,
    /// the Dock, the menu bar and system panels are on other levels than an app's windows.
    static func leadsAway(_ press: NSEvent.EventType, holding modifiers: NSEvent.ModifierFlags, onLevel level: Int?) -> Bool {
        press == .leftMouseDown && !modifiers.contains(.command) && level == NSWindow.Level.normal.rawValue
    }

    private typealias MainConnection = @convention(c) () -> Int32
    private typealias GetLevel = @convention(c) (Int32, CGWindowID, UnsafeMutablePointer<Int32>) -> Int32
    /// Private, so looked up rather than linked.
    private static let mainConnection = symbol("CGSMainConnectionID", as: MainConnection.self)
    private static let getLevel = symbol("CGSGetWindowLevel", as: GetLevel.self)

    private static func symbol<T>(_ name: String, as type: T.Type) -> T? {
        dlsym(UnsafeMutableRawPointer(bitPattern: -2), name).map { unsafeBitCast($0, to: type) }
    }

    /// The public window list tells the level too, but holds the main thread until the app's last window change is done.
    private static func level(of window: Int) -> Int? {
        var level: Int32 = 0
        guard let mainConnection, let getLevel, getLevel(mainConnection(), CGWindowID(clamping: window), &level) == 0 else { return nil }
        return Int(level)
    }

    /// Stops watching. A no-op when nothing is installed, so a caller may stop what it never started.
    func stop() {
        if let monitor { GlobalEvents.shared.remove(monitor) }
        monitor = nil
        Self.handlers[ObjectIdentifier(self)] = nil
    }
}
