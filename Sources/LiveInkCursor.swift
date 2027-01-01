import AppKit
import os

/// The mouse pointer while live ink holds it, over whatever app is under it.
///
/// macOS takes the cursor only from the app in front, which live ink never is. The window server's private
/// `SetsCursorInBackground` lifts that for Vignette, and is on only while the pointer is held: left on, the last
/// cursor set can stay over other apps (measured on macOS 15.7). The app underneath goes on setting its own
/// cursor, so this one is set again at each refresh.
@MainActor
final class LiveInkCursor {
    private var choice: ScreenLink?
    private var refreshes: ScreenLink?
    private var picker: NSKeyValueObservation?
    private var choose: () -> NSCursor = { .arrow }
    private let setter = CursorSetter()
    var marker = PointerMarkerGrowth()

    var isHeld: Bool { choice != nil }

    /// Shows what `choose` answers at each refresh, until `letGo` or a screenshot's picker, which has a cursor of its
    /// own. Without the private calls the pointer stays the app's own.
    func hold(_ choose: @escaping () -> NSCursor) {
        self.choose = choose
        guard !isHeld, setter.begin(with: choose()) else { return }
        choice = ScreenLink(self, #selector(chooseAgain), fullRate: true)
        refreshes = ScreenLink(setter, #selector(CursorSetter.refresh), fullRate: true, thread: CursorSetter.thread)
        picker = LiveVeilScreenshotWatch.pickerStarting { [weak self] in self?.letGo(to: .arrow) }
    }

    /// Gives the pointer back to the app under it. `cursor` shows where Vignette has the pointer itself.
    func letGo(to cursor: NSCursor) {
        guard isHeld else { return }
        choice?.invalidate()
        refreshes?.invalidate()
        choice = nil
        refreshes = nil
        picker = nil
        setter.end(on: cursor)
    }

    /// Shows what `choose` answers now, ahead of the next refresh, and tells `done` how long the window server took.
    func change(done: @escaping @MainActor @Sendable (CFTimeInterval) -> Void = { _ in }) {
        guard isHeld else { return done(0) }
        setter.cursor = choose()
        setter.setNow { took in DispatchQueue.main.async { done(took) } }
    }

    /// Shows what `choose` answers again and again for a moment. macOS gives the app whose window takes the keys an arrow, some
    /// milliseconds after the window took them, and one set a refresh leaves that arrow up for a frame.
    func keepAsKeysCome() {
        guard isHeld else { return }
        setter.cursor = choose()
        setter.keep(for: 0.06)
    }

    @objc private func chooseAgain() { setter.cursor = choose() }
}

/// Sets the cursor at each refresh, on a thread of its own: `NSCursor.set` waits for the window server, which took up
/// to 25 ms on a busy Mac (measured in a VM on macOS 15.7), and the main thread has frames to draw.
private final class CursorSetter: NSObject, @unchecked Sendable {
    static let thread = LinkThread(name: "\(Identity.bundleID).live-ink-cursor")

    /// What the next refresh sets, or nil for nothing.
    var cursor: NSCursor? {
        get { held.withLockUnchecked { $0 } }
        set { held.withLockUnchecked { $0 = newValue } }
    }
    private let held = OSAllocatedUnfairLock<NSCursor?>(uncheckedState: nil)
    /// How long each set took. Only `thread` touches it.
    private var times: [CFTimeInterval] = []

    /// False when macOS has no such calls.
    func begin(with cursor: NSCursor) -> Bool {
        guard let calls = Self.calls else { return false }
        self.cursor = cursor
        Self.thread.perform { [self] in
            times = []
            Self.setsInBackground(true, calls)
            refresh()
        }
        return true
    }

    @objc func refresh() { set() }

    func setNow(done: @escaping @Sendable (CFTimeInterval) -> Void) {
        Self.thread.perform { [self] in done(set()) }
    }

    func keep(for time: CFTimeInterval) {
        Self.thread.perform { [self] in
            let end = CACurrentMediaTime() + time
            while cursor != nil, CACurrentMediaTime() < end {
                set()
                usleep(1000)
            }
        }
    }

    @discardableResult
    private func set() -> CFTimeInterval {
        guard let cursor else { return 0 }
        let began = CACurrentMediaTime()
        cursor.set()
        let took = CACurrentMediaTime() - began
        times.append(took)
        return took
    }

    func end(on cursor: NSCursor) {
        guard let calls = Self.calls else { return }
        self.cursor = nil
        nonisolated(unsafe) let cursor = cursor
        Self.thread.perform { [self] in
            Self.setsInBackground(false, calls)
            cursor.set()
            Log.write("[live-ink] cursor let go sets=\(times.count) "
                + String(format: "ms mean=%.3f max=%.3f", times.reduce(0, +) / Double(max(times.count, 1)) * 1000, (times.max() ?? 0) * 1000))
        }
    }

    // MARK: The private property

    private typealias Calls = (mainConnection: MainConnection, setProperty: SetProperty)
    private typealias MainConnection = @convention(c) () -> Int32
    private typealias SetProperty = @convention(c) (Int32, Int32, CFString, CFTypeRef) -> Int32

    /// Private, so looked up rather than linked.
    private static let calls: Calls? = {
        guard let mainConnection = symbol("CGSMainConnectionID", as: MainConnection.self),
              let setProperty = symbol("CGSSetConnectionProperty", as: SetProperty.self) else {
            Log.write("[live-ink] the pointer stays an arrow: macOS has no CGSSetConnectionProperty")
            return nil
        }
        return (mainConnection, setProperty)
    }()

    private static func symbol<T>(_ name: String, as type: T.Type) -> T? {
        dlsym(UnsafeMutableRawPointer(bitPattern: -2), name).map { unsafeBitCast($0, to: type) }
    }

    private static func setsInBackground(_ on: Bool, _ calls: Calls) {
        let connection = calls.mainConnection()
        let status = calls.setProperty(connection, connection, "SetsCursorInBackground" as CFString, on ? kCFBooleanTrue : kCFBooleanFalse)
        if status != 0 { Log.write("[live-ink] error SetsCursorInBackground \(on ? "on" : "off") status=\(status)") }
    }
}
