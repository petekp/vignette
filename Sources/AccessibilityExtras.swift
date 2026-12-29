import Foundation

/// What the Accessibility permission adds where the shortcut and live ink work without it
/// (`AccessibilityPermission.isOptional`), for setup's page about it and the Settings window's row.
struct AccessibilityExtras {
    struct Extra: Identifiable {
        let title: String
        let without: String
        var id: String { title }
    }

    let shortcut: HotKeySpec?
    let pair: String
    let agent: String

    @MainActor init(shortcut: String, pair: LiveInkChord, agent: AgentClient) {
        self.shortcut = HotKeySpec.parse(shortcut)
        self.pair = pair.glyphs
        self.agent = LiveNotePopover.Responder.able(agent).name
    }

    var list: [Extra] {
        [typing,
         Extra(title: "\(agent) can tell which page or file you mean",
               without: "With it, \(agent) gets the web page's address or the file's location. Without it, only the window's picture and title."),
         Extra(title: "You can type a comment while still holding \(pair)", without: "Without it, let go of both keys, then type."),
        ].compactMap { $0 }
    }

    /// The Settings row's line.
    var summary: String {
        let comments = "\(agent) can tell which page or file you mean, and you can type a comment while still holding \(pair)."
        guard let typing else { return comments }
        return "\(typing.title), \(comments)"
    }

    /// Without the permission Vignette can't tell a double tap from typing that uses the same key. A key
    /// combination has no such mix-up.
    private var typing: Extra? {
        guard let key = shortcut?.doubleTapKey else { return nil }
        let isShift = key.word == "shift"
        let mistake = isShift ? "type AB, pressing \(key.label) for each letter" : "press two key commands with \(key.label)"
        return Extra(title: "\(isShift ? "Typing two capitals fast" : "Pressing two key commands fast") won't open your screenshots",
                     without: "Without it, your screenshots can open when you pause, then quickly \(mistake).")
    }

    static let worksWithout = "Your shortcut and comments work without it."
    /// What macOS's warnings say, said before the person meets them.
    static let warning = "macOS will warn that an app with this permission can read and control everything on your Mac. That is what it allows."
    static let onlySomeApps = "It needs all apps. With only some, macOS can interrupt a comment."
}
