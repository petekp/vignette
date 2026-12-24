import CoreGraphics

/// What a capture made as a pin was placed shows: the person's marks where they were then, and where their
/// windows stood. It decides whether an ask can use the capture, and where the marks are in it.
struct LiveCapturedInk: Equatable {
    /// In global top-left points.
    let ink: [Mark]
    let windows: [CGWindowID: CGRect]
    /// Menus were open, which a later capture would not show.
    let showsMenu: Bool

    /// `asked` as the capture shows them, for windows that now stand at `windows`. Nil when the ask needs a
    /// capture of its own: this one is of other marks, or a window has moved, closed or changed size since. A
    /// capture that shows a menu is used even then, with the marks where they were.
    func marks(for asked: [Mark], windows now: [CGWindowID: CGRect]) -> [Mark]? {
        guard Set(ink.map(\.id)) == Set(asked.map(\.id)) else { return nil }
        if windows == now { return asked }
        guard showsMenu else { return nil }
        return asked.compactMap { mark in
            var then = ink.first { $0.id == mark.id }
            then?.livePin?.words = mark.livePin?.words ?? ""
            return then
        }
    }
}
