import AppKit

/// Logs each drag on the editor's window under the tag `[drag-watch]`, to find where a drag's events
/// go when a shape stops following the pointer. A drag logs its press and its release. It also logs
/// the first drag event the editor view missed, the first that went to another window, a pause
/// while the button is held and the pointer moves, a release that never arrived, and a gesture
/// that ended by any input but its release. A click with no drag logs nothing. While a drag is
/// held it also logs the first drag and the release the window passed on without the editor taking
/// it, what the window then held, and any change of key window, active app, first responder or
/// trackpad pressure stage, so the moment the editor lost the drag lines up with its cause.
/// Temporary: `docs/rules/editor-and-drawings.md` says when it goes and every hook to remove with it.
@MainActor
final class EditorDragWatch {
    private struct Drag {
        let number: Int
        let pressed: TimeInterval
        let pressedAt: NSPoint
        var viewPressed = false
        var started = false
        var appDrags = 0
        var otherWindowDrags = 0
        var viewDrags = 0
        var viewReleased = false
        var lastEvent: TimeInterval
        var lastPointer: NSPoint
        var missedLogged = false
        var paused = false
        /// The drawing's marks and pins at the last drag the editor took.
        var contents: String?
        var notTakenLogged = false
        var releaseNotTakenLogged = false
        var fellToWindow = 0
        var pressureStage = 0
        var trackpadGestures: Set<UInt> = []
    }

    /// A pause in the drag events this long, with the button held and the pointer moved, is logged.
    private static let pauseSeconds: TimeInterval = 0.25
    /// The button up this long with no release event ends the drag as not released.
    private static let lostReleaseSeconds: TimeInterval = 0.5
    /// How far the pointer must move during a pause, in points, for the pause to be logged.
    private static let pauseTravel: CGFloat = 4
    private static var count = 0

    private weak var window: NSWindow?
    private let core: () -> EditorCore?
    private var monitor: Any?
    private var observers: [NSObjectProtocol] = []
    private var ticker: Timer?
    private var drag: Drag?

    /// `core`: the editor's core now, for the log.
    init(core: @escaping () -> EditorCore?) {
        self.core = core
    }

    /// The editor view in the watched window.
    private var view: EditorView? { window?.contentView.flatMap(Self.editor(in:)) }

    private static func editor(in view: NSView) -> EditorView? {
        if let editor = view as? EditorView { return editor }
        return view.subviews.lazy.compactMap(editor(in:)).first
    }

    /// The editor's gesture under way.
    private func gesture() -> String { core()?.gesture.map { Self.name($0.phase) } ?? "none" }
    private func drawingContents() -> String { core().map { Self.contents($0.drawing) } ?? "-" }

    /// Watches the presses on `window`, or nothing when it is nil.
    func watch(_ window: NSWindow?) {
        self.window = window
        (window as? AnnotationWindow)?.dragWatch = self
        if window == nil {
            end(released: false, why: "editor left its window")
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
            for observer in observers { NotificationCenter.default.removeObserver(observer) }
            observers = []
            return
        }
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp, .pressure, .magnify, .rotate, .swipe, .smartMagnify]) { [weak self] event in
            MainActor.assumeIsolated { self?.app(event) }
            return event
        }
        let center = NotificationCenter.default
        let changes: [(Notification.Name, String)] = [
            (NSWindow.didBecomeKeyNotification, "became key"), (NSWindow.didResignKeyNotification, "resigned key"),
            (NSApplication.didBecomeActiveNotification, "app became active"), (NSApplication.didResignActiveNotification, "app resigned active"),
        ]
        observers = changes.map { name, words in
            center.addObserver(forName: name, object: nil, queue: nil) { [weak self] note in
                let subject = note.object as? NSWindow
                MainActor.assumeIsolated { self?.during((subject.map { Self.describe($0) + " " } ?? "") + words) }
            }
        }
    }

    /// The editor's count of drags and releases taken, before the window passes `event` on, or nil
    /// when no drag is held.
    func windowWillSend(_ event: NSEvent) -> Int? {
        guard let drag else { return nil }
        return drag.viewDrags + (drag.viewReleased ? 1 : 0)
    }

    /// The window passed `event` on, and the editor had taken `before` drags and releases then.
    func windowSent(_ event: NSEvent, before: Int) {
        guard var drag, drag.viewDrags + (drag.viewReleased ? 1 : 0) == before else { return }
        let isRelease = event.type == .leftMouseUp
        if isRelease ? drag.releaseNotTakenLogged : drag.notTakenLogged { return }
        if isRelease { drag.releaseNotTakenLogged = true } else { drag.notTakenLogged = true }
        self.drag = drag
        Log.write("[drag-watch] #\(drag.number) window did not give the editor its \(isRelease ? "release" : "drag") "
                  + "app=\(drag.appDrags) view=\(drag.viewDrags) fellToWindow=\(drag.fellToWindow) \(windowState(event)) gesture=\(gesture())")
    }

    /// `event` went up the responder chain from a view in the window to the window itself.
    func fellToWindow(_ event: NSEvent) {
        drag?.fellToWindow += 1
    }

    /// The window's first responder changed to `responder`.
    func firstResponderChanged(to responder: NSResponder?) {
        during("first responder \(responder.map { String(describing: type(of: $0)) } ?? "none")")
    }

    /// Logs a change that happened while a drag is held.
    private func during(_ change: String) {
        guard let drag else { return }
        Log.write("[drag-watch] #\(drag.number) during the drag: \(change) app=\(drag.appDrags) view=\(drag.viewDrags)")
    }

    /// What the window held when it passed `event` on: the view a press there hits, the key and
    /// first responder, the editor's place, the child windows and the window on screen under the
    /// pointer.
    private func windowState(_ event: NSEvent) -> String {
        let hit = window?.contentView?.hitTest(event.locationInWindow)
        let hitName = hit.map { $0 === view ? "editor" : String(describing: type(of: $0)) } ?? "none"
        let editorPlace = view == nil ? "not in window" : "in window"
        let children = window?.childWindows?.map { Self.describe($0) + ($0.isVisible ? "" : "(hidden)") }.joined(separator: ",") ?? ""
        return "hit=\(hitName) editor=\(editorPlace) key=\(window?.isKeyWindow == true ? "yes" : "no") "
            + "keyWindow=\(Self.describe(NSApp.keyWindow)) active=\(NSApp.isActive ? "yes" : "no") "
            + "first=\(window?.firstResponder.map { String(describing: type(of: $0)) } ?? "none") children=[\(children)] "
            + "under=\(Self.windowUnder(NSEvent.mouseLocation)) at=\(Self.point(NSEvent.mouseLocation)) "
            + "front=\(NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "none")"
    }

    /// The editor's core took `input`, and its gesture went from `before` to `after`.
    func reduced(_ input: EditorCore.Input, from before: EditorCore.Gesture?, to after: EditorCore.Gesture?, drawing: Drawing) {
        switch input {
        case .pointerPressed: drag?.viewPressed = true
        case .pointerDragged:
            drag?.viewDrags += 1
            drag?.contents = Self.contents(drawing)
        case .pointerReleased: drag?.viewReleased = true
        default: break
        }
        guard let before else { return }
        let replaced = after.map { $0.phase == .pressed && before.phase != .pressed } ?? true
        guard replaced else { return }
        if case .pointerReleased = input { return }
        let event = NSApp.currentEvent
        Log.write("[drag-watch] \(drag.map { "#\($0.number) " } ?? "")gesture \(Self.name(before.phase)) ended by=\(Self.name(input)) "
                  + "event=\(event.map { "\($0.type.rawValue)" } ?? "none") eventWindow=\(Self.describe(event?.window)) "
                  + "buttons=\(NSEvent.pressedMouseButtons) at=\(Self.point(NSEvent.mouseLocation)) now=\(Self.contents(drawing)) "
                  + "app=\(drag?.appDrags ?? 0) view=\(drag?.viewDrags ?? 0)")
    }

    /// An event the app took from the window server, before any window handles it.
    private func app(_ event: NSEvent) {
        let now = ProcessInfo.processInfo.systemUptime
        switch event.type {
        case .leftMouseDown:
            guard event.window === window else { return }
            end(released: false, why: "a new press came first")
            Self.count += 1
            drag = Drag(number: Self.count, pressed: now, pressedAt: NSEvent.mouseLocation, lastEvent: now, lastPointer: NSEvent.mouseLocation)
            pressState = windowState(event)
            startTicking()
        case .leftMouseDragged:
            guard var drag else { return }
            if !drag.started {
                drag.started = true
                Log.write("[drag-watch] #\(drag.number) press at=\(Self.point(drag.pressedAt)) view=\(drag.viewPressed ? "yes" : "no") gesture=\(gesture()) "
                          + "editorFrame=\(editorFrameOnScreen()) \(pressState)")
            }
            // The view handles each event before the next reaches the app, so the counts match here.
            if drag.appDrags != drag.viewDrags, !drag.missedLogged {
                drag.missedLogged = true
                Log.write("[drag-watch] #\(drag.number) view missed drags app=\(drag.appDrags) view=\(drag.viewDrags) gesture=\(gesture())")
            }
            if event.window === window {
                drag.appDrags += 1
            } else {
                if drag.otherWindowDrags == 0 {
                    Log.write("[drag-watch] #\(drag.number) drag went to another window \(Self.describe(event.window)) at=\(Self.point(NSEvent.mouseLocation))")
                }
                drag.otherWindowDrags += 1
            }
            if drag.paused {
                drag.paused = false
                Log.write("[drag-watch] #\(drag.number) drags resumed after=\(Self.seconds(now - drag.lastEvent)) at=\(Self.point(NSEvent.mouseLocation))")
            }
            drag.lastEvent = now
            drag.lastPointer = NSEvent.mouseLocation
            self.drag = drag
        case .leftMouseUp:
            guard drag != nil else { return }
            drag?.lastEvent = now
            // The view takes the release after this monitor; the line reports what it made of it.
            DispatchQueue.main.async { [weak self] in self?.end(released: true, why: nil) }
        case .pressure:
            guard var drag, event.stage != drag.pressureStage else { return }
            drag.pressureStage = event.stage
            self.drag = drag
            during("pressure stage \(event.stage)")
        default:
            guard var drag, drag.trackpadGestures.insert(event.type.rawValue).inserted else { return }
            self.drag = drag
            during("trackpad gesture event=\(event.type.rawValue)")
        }
    }

    /// The press's window state, logged with the press once it drags.
    private var pressState = ""

    /// The editor's bounds on screen, as x,y,width,height with y up from the bottom of the main screen.
    private func editorFrameOnScreen() -> String {
        guard let view, let window = view.window else { return "none" }
        let rect = window.convertToScreen(view.convert(view.bounds, to: nil))
        return "\(Int(rect.minX)),\(Int(rect.minY)),\(Int(rect.width)),\(Int(rect.height))"
    }

    private func startTicking() {
        ticker?.invalidate()
        let timer = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(timer, forMode: .common)
        ticker = timer
    }

    private func tick() {
        guard var drag else { return }
        let now = ProcessInfo.processInfo.systemUptime
        let quiet = now - drag.lastEvent
        let held = NSEvent.pressedMouseButtons & 1 != 0
        if !held, quiet > Self.lostReleaseSeconds {
            return end(released: false, why: "button up with no release event")
        }
        let pointer = NSEvent.mouseLocation
        let travel = hypot(pointer.x - drag.lastPointer.x, pointer.y - drag.lastPointer.y)
        if held, !drag.paused, quiet > Self.pauseSeconds, travel > Self.pauseTravel {
            drag.paused = true
            self.drag = drag
            Log.write("[drag-watch] #\(drag.number) drags stopped with the button held for=\(Self.seconds(quiet)) "
                      + "pointer=\(Self.point(pointer)) last=\(Self.point(drag.lastPointer)) app=\(drag.appDrags) view=\(drag.viewDrags) "
                      + "under=\(Self.windowUnder(pointer)) key=\(Self.describe(NSApp.keyWindow)) "
                      + "front=\(NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "none") gesture=\(gesture())")
        }
    }

    /// Logs the drag's release, or that it had none, and stops watching it.
    private func end(released: Bool, why: String?) {
        guard let drag else { return }
        self.drag = nil
        ticker?.invalidate()
        ticker = nil
        let unusual = !released || !drag.viewPressed || drag.appDrags != drag.viewDrags || drag.otherWindowDrags > 0 || drag.paused
        guard drag.started || unusual else { return }
        let took = Self.seconds(ProcessInfo.processInfo.systemUptime - drag.pressed)
        let outcome = released ? "release view=\(drag.viewReleased ? "yes" : "no")" : "no release (\(why ?? "unknown"))"
        Log.write("[drag-watch] #\(drag.number) \(outcome) after=\(took) app=\(drag.appDrags) view=\(drag.viewDrags) "
                  + "other=\(drag.otherWindowDrags) at=\(Self.point(NSEvent.mouseLocation)) gesture=\(gesture()) "
                  + "drawing=\(drag.contents ?? "-")→\(drawingContents())")
    }

    private static func contents(_ drawing: Drawing) -> String { "\(drawing.marks.count)m\(drawing.pins.count)p" }

    /// An enum case's name, without its values.
    private static func name(_ value: Any) -> String { String(String(describing: value).prefix { $0 != "(" }) }

    private static func point(_ point: NSPoint) -> String { "\(Int(point.x)),\(Int(point.y))" }
    private static func seconds(_ seconds: TimeInterval) -> String { String(format: "%.2fs", seconds) }

    private static func describe(_ window: NSWindow?) -> String {
        guard let window else { return "none" }
        return "\(type(of: window))#\(window.windowNumber)"
    }

    /// The frontmost window under `point` on screen, of any app, by its owner's name and level.
    private static func windowUnder(_ point: NSPoint) -> String {
        let number = NSWindow.windowNumber(at: point, belowWindowWithWindowNumber: 0)
        if let own = NSApp.window(withWindowNumber: number) { return describe(own) }
        let info = (CGWindowListCopyWindowInfo(.optionIncludingWindow, CGWindowID(number)) as? [[String: Any]])?.first
        let owner = info?[kCGWindowOwnerName as String] as? String ?? "unknown"
        let layer = info?[kCGWindowLayer as String] as? Int ?? -1
        return "\(owner)#\(number)@\(layer)"
    }
}
