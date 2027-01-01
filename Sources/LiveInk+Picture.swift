import AppKit

// MARK: What an ask's picture is of

extension LiveInk {
    /// What the picture of an ask about `about` is of, from the windows on the screen now.
    func picturePlan(for about: [Mark]) -> LivePacket.Plan {
        let asked = about.filter { $0.kind != .text }.compactMap { mark in
            mark.askedExtent().map { LivePacket.Asked(id: mark.id, box: $0, window: window(of: mark.id)) }
        }
        return LivePacket.plan(for: asked, windows: LivePacket.listed(windowList), screens: StateReport.screenFrames)
    }

    func inkWindows(of marks: [Mark]) -> [Mark.ID: CGWindowID] {
        Dictionary(uniqueKeysWithValues: marks.compactMap { mark in window(of: mark.id).map { (mark.id, $0) } })
    }

    /// The window a mark is on, or goes onto once the menu it was drawn over has closed.
    func window(of id: Mark.ID) -> CGWindowID? { windows.window(of: id) ?? pinsAfterMenus[id] }

    /// Where the pointer is, in global top-left points.
    static var pointer: CGPoint {
        let pointer = LiveInkTap.pointer
        return CGPoint(x: pointer.x, y: StateReport.primaryHeight - pointer.y)
    }

    /// The box an answer is placed against: round the ink asked about, with a square round a point pin's
    /// tip, or for an ask with no ink, the same square round the pointer, which a note by the
    /// pointer hangs from (`pointerPlace`).
    static func askedBox(_ about: [Mark], spot: CGPoint?) -> CGRect {
        let reach = max(Settings.shared.data.ui.liveInkNoteClearance, 1)
        let ink = about.compactMap { $0.askedExtent(reach: reach) }.reduce(CGRect.null) { $0.union($1) }
        guard ink.isNull, let spot else { return ink }
        return CGRect(x: spot.x - reach, y: spot.y - reach, width: reach * 2, height: reach * 2)
    }
}
