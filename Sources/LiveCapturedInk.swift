import CoreGraphics

/// What a capture made as a pin was placed shows: the person's marks where they were then, and where their
/// windows stood. It decides whether an ask can use the capture, and where the marks are in it.
struct LiveCapturedInk: Equatable {
    /// In global top-left points.
    private(set) var ink: [Mark]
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

    /// Whether the picture shows the place of pin `id` on `window`, which reached it then.
    func showsPlace(of id: Mark.ID, on window: CGWindowID) -> Bool {
        guard let then = windows[window], let mark = ink.first(where: { $0.id == id }) else { return false }
        return then.contains(LiveWindows.point(of: mark))
    }

    /// The picture with `asked` alone, where it shows them, for an ask about a pin whose window no longer reaches its place.
    /// Nil when it does not show every one of `fresh`, the pins no ask has been about.
    func asLastPicture(of asked: [Mark], fresh: Set<Mark.ID>) -> LiveCapturedInk? {
        var last = self
        last.isLastPicture = true
        return last.marks(for: asked, fresh: fresh, windows: [:]).map { LiveCapturedInk(ink: $0, new: fresh, windows: windows, showsMenu: false) }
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
        guard isLastPicture else { return windows == now && shows(asked) ? asked : nil }
        return asked.compactMap { mark in
            var then = ink.first { $0.id == mark.id }
            then?.livePin?.words = mark.livePin?.words ?? ""
            return then
        }
    }

    /// Whether the person has moved none of `asked` since.
    private func shows(_ asked: [Mark]) -> Bool {
        asked.allSatisfy { mark in
            guard let then = ink.first(where: { $0.id == mark.id })?.livePin?.place, let now = mark.livePin?.place else { return true }
            return LiveBoxSides(from: then, to: now).largest < 0.01
        }
    }

    /// Whether this picture, drawn again with `marks` where they are now, would do for one of them that cannot be taken, their
    /// windows being at `now`.
    func canStandIn(for marks: [Mark], windows now: [CGWindowID: CGRect]) -> Bool {
        windows == now && Set(ink.map(\.id)) == Set(marks.map(\.id))
    }

    // MARK: Moving a pin in the last picture

    /// Where pin `id` can go in the last picture, taken as `plan` says, in points from the top left of its `window`, which has `size`
    /// now. Nil when the picture does not show that window.
    func room(for id: Mark.ID, on window: CGWindowID, of size: CGSize, in plan: LivePacket.Plan) -> CGRect? {
        guard let then = windows[window], ink.contains(where: { $0.id == id }) else { return nil }
        let pictured: CGRect
        switch plan {
        case .window(let shown):
            guard shown == window else { return nil }
            pictured = then
        case .area(let rect, let shown, let alone):
            guard shown.contains(window), !alone.contains(where: { $0.window == window }) else { return nil }
            pictured = rect.intersection(then)
        }
        let room = pictured.offsetBy(dx: -then.minX, dy: -then.minY).intersection(CGRect(origin: .zero, size: size))
        return room.isEmpty ? nil : room
    }

    /// The person put pin `id` at `place`, in points from its window's top left: it is there in the last picture too, where the
    /// window was then.
    mutating func move(_ id: Mark.ID, to place: Pin.Place, on window: CGWindowID, markStyle: MarkStyle) {
        guard let then = windows[window], let index = ink.firstIndex(where: { $0.id == id }) else { return }
        ink[index].put(at: place.offsetBy(CGVector(dx: then.minX, dy: then.minY)), markStyle: markStyle)
    }
}
