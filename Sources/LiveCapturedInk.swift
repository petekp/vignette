import CoreGraphics

/// What a capture made as a pin was placed shows: the person's marks where they were then, and where their
/// windows stood. It decides whether an ask can use the capture, and where the marks are in it.
struct LiveCapturedInk: Equatable {
    /// In global top-left points.
    let ink: [Mark]
    /// The pins no ask had been about, whose windows the picture is of. Another ask's pins may be in `ink` too.
    let new: Set<Mark.ID>
    let windows: [CGWindowID: CGRect]
    /// It shows what a later capture would not: menus that were open, or a pin's window that has closed since.
    private(set) var isLastPicture: Bool

    init(ink: [Mark], new: Set<Mark.ID>, windows: [CGWindowID: CGRect], showsMenu: Bool) {
        self.ink = ink
        self.new = new
        self.windows = windows
        isLastPicture = showsMenu
    }

    /// The window under these pins closed, and they stayed where they were.
    mutating func windowClosed(under ids: Set<Mark.ID>) {
        if !new.isDisjoint(with: ids) { isLastPicture = true }
    }

    /// Whether the picture is of these pins, `fresh` being the ones no ask has been about. The last picture of
    /// something is also used when a pin has gone since, or another ask's pin has come.
    func isOf(_ asked: Set<Mark.ID>, fresh: Set<Mark.ID>) -> Bool {
        guard isLastPicture else { return asked == Set(ink.map(\.id)) && fresh == new }
        return fresh.isEmpty == new.isEmpty && fresh.isSubset(of: new)
    }

    /// `asked` as the capture shows them, for windows that now stand at `windows`. Nil when the ask needs a
    /// capture of its own: this one is of other pins, or a window has moved, closed or changed size since. The last
    /// picture of something is used even then, with the marks it shows, where they were.
    func marks(for asked: [Mark], fresh: Set<Mark.ID>, windows now: [CGWindowID: CGRect]) -> [Mark]? {
        guard isOf(Set(asked.map(\.id)), fresh: fresh) else { return nil }
        guard isLastPicture else { return windows == now ? asked : nil }
        return asked.compactMap { mark in
            var then = ink.first { $0.id == mark.id }
            then?.livePin?.words = mark.livePin?.words ?? ""
            return then
        }
    }
}
