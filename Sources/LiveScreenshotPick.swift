import AppKit

extension NSWindow {
    private typealias MainConnection = @convention(c) () -> Int32
    private typealias SetProperty = @convention(c) (Int32, CGWindowID, CFString, CFTypeRef) -> Int32
    /// Private, so looked up rather than linked.
    private static let mainConnection = symbol("CGSMainConnectionID", as: MainConnection.self)
    private static let setProperty = symbol("CGSSetWindowProperty", as: SetProperty.self)

    private static func symbol<T>(_ name: String, as type: T.Type) -> T? {
        dlsym(UnsafeMutableRawPointer(bitPattern: -2), name).map { unsafeBitCast($0, to: type) }
    }

    /// On macOS 27, has a screenshot of one window pass over this window and take the one below it, as if this one were not
    /// there. Everything else still shows it: the screen, a screenshot of an area or the whole screen, and a
    /// recording. `screencapture` reads the property from the window under the pointer. macOS 15's does not.
    ///
    /// The window server keeps it for as long as it keeps the window, so a window AppKit makes anew needs it again.
    func passOverInWindowScreenshots() {
        guard windowNumber > 0, let connection = Self.mainConnection, let set = Self.setProperty,
              set(connection(), CGWindowID(windowNumber), "IgnoreForScreencaptureWindowSelection" as CFString, kCFBooleanTrue) == 0 else {
            Log.write("[live-ink] a window screenshot can take \(type(of: self)) window=\(windowNumber)")
            return
        }
    }
}
