import CoreGraphics
import Foundation

/// Which sent notes' windows the person has pressed, scrolled or typed in since each note went. Pure, like
/// `NoteCardWait`: `LiveNoteWindowUseWatch` hears the input.
struct LiveNoteWindowUse: Equatable {
    enum Kind: String { case press, scroll, typing }

    /// The app's front window, which the keys go to, and the other apps' panels over it, by id.
    struct Front: Equatable {
        let window: CGWindowID
        let panels: Set<CGWindowID>
    }

    /// The front window has stayed the same since `since`.
    private struct Stay: Equatable {
        let window: CGWindowID
        let since: TimeInterval
        var seen: TimeInterval
        var presses: UInt32
        /// When a key press was first seen that can only have gone to this window.
        var typedAt: TimeInterval?
    }

    /// How long the window must be in front before a key press is seen and after it. macOS counts a press late, so one
    /// seen sooner may be from the window before, and a window that goes sooner was left with the keyboard, as ⌘Tab does.
    static let settle = KeyQuiet.seconds
    /// Looks further apart than this can have missed another window coming to the front and going.
    static let longestGap: TimeInterval = 1.5

    /// The window of each note still waiting.
    private(set) var windows: [String: CGWindowID] = [:]
    /// How the person first used the window of each note, for those whose window they used.
    private(set) var kinds: [String: Kind] = [:]
    private var stay: Stay?
    /// The panels over the front window at the first look since the last note went. One that comes later may have the keys.
    private var panelsBefore: Set<CGWindowID>?

    var isListening: Bool { windows.keys.contains { kinds[$0] == nil } }

    /// `windows` are the notes waiting now. What the person did before a note went does not count for it.
    mutating func follow(_ windows: [String: CGWindowID]) {
        let hasNewNote = windows.keys.contains { self.windows[$0] == nil }
        if hasNewNote { (stay, panelsBefore) = (nil, nil) }
        self.windows = windows
        kinds = kinds.filter { windows[$0.key] != nil }
    }

    mutating func used(_ window: CGWindowID, by kind: Kind) {
        for (note, its) in windows where its == window && kinds[note] == nil { kinds[note] = kind }
    }

    /// One look at the keyboard: `presses`, how many key presses there have been in any app, and `front`, nil when
    /// the keys go to Vignette or a modifier is held.
    mutating func look(at front: Front?, presses: UInt32, now: TimeInterval) {
        guard let front else {
            stay = nil
            return
        }
        let before = panelsBefore ?? front.panels
        panelsBefore = before
        guard front.panels.isSubset(of: before) else {
            stay = nil
            return
        }
        guard var current = stay, current.window == front.window, now - current.seen <= Self.longestGap else {
            stay = Stay(window: front.window, since: now, seen: now, presses: presses)
            return
        }
        if presses != current.presses, current.typedAt == nil, now - current.since >= Self.settle { current.typedAt = now }
        (current.presses, current.seen) = (presses, now)
        stay = current
        if let typed = current.typedAt, now - typed >= Self.settle { used(front.window, by: .typing) }
    }

    /// The front window of `app` in `infos`, the on-screen window list's entries front to back, and the panels of
    /// apps other than it and Vignette, `own`, that are listed over it.
    static func front(of app: pid_t, in infos: [[String: Any]], own: pid_t) -> Front? {
        guard let window = WindowList.front(of: app, in: infos) else { return nil }
        let over = infos.prefix { ($0[kCGWindowNumber as String] as? CGWindowID) != window }
        let panels = over.filter { info in
            let owner = info[kCGWindowOwnerPID as String] as? pid_t
            return owner != app && owner != own && (WindowList.bounds(info).map(WindowList.canCover) ?? false)
        }
        return Front(window: window, panels: Set(panels.compactMap { $0[kCGWindowNumber as String] as? CGWindowID }))
    }
}
