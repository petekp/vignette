import AppKit

// MARK: The capture made as a pin is placed

extension LiveInk {
    /// A packet, being captured or done, and what it was captured of. One made as a pin is placed lets its text
    /// move the note clear of the window's text, and the ask need not capture again.
    struct Prepared {
        var of: LiveCapturedInk
        let plan: LivePacket.Plan
        let packet: Task<LivePacket, Error>
        var glance: Task<LivePacket.Glance?, Never>?
    }

    /// How long the menus open under a new pin wait for their picture before they are closed.
    static let revealLimit: TimeInterval = 0.8

    /// Starts capturing the window under the pins as one is placed, with the chord still held, so the ask
    /// need not wait for a capture and shows the menus open now (`showingMenu`). The glance at the window comes
    /// long before the packet.
    func prefetch(at point: CGPoint, showingMenu: Bool = false) {
        prepared?.packet.cancel()
        let person = ink
        let new = newInk
        let plan = picturePlan(for: new)
        let inkWindows = inkWindows(of: person)
        let ui = Settings.shared.data.ui
        let (glances, glanced) = AsyncStream<LivePacket.Glance>.makeStream()
        let packet = Task { @MainActor in
            defer { glanced.finish() }
            return try await LivePacket.build(plan, at: point, ink: person, inkWindows: inkWindows, style: ui.textStyle,
                                              markStyle: ui.markStyle, glanced: { glanced.yield($0) })
        }
        let glance = Task { @MainActor () -> LivePacket.Glance? in
            for await glance in glances { return glance }
            return nil
        }
        let captured = LiveCapturedInk(ink: person, new: Set(new.map(\.id)), windows: windowFrames(of: person), showsMenu: showingMenu)
        prepared = Prepared(of: captured, plan: plan, packet: packet, glance: glance)
    }

    /// The pins stayed where they were as their window closed, so its picture is the last of it.
    func keepLastPicture(under ids: Set<Mark.ID>) {
        prepared?.of.windowClosed(under: ids)
        for id in captures.keys { captures[id]?.of.windowClosed(under: ids) }
        if !isOfPinsNow(prepared) { takeBackPicture() }
    }

    /// The pins an ask gave back are asked about again with its picture.
    func takeBackPicture() {
        guard !newInk.isEmpty, let latest = captures.keys.filter({ isOfPinsNow(captures[$0]) }).max() else { return }
        dropPrepared()
        prepared = captures.removeValue(forKey: latest)
        // A window still open may show something else by now: with no glance, opening the field captures it again.
        if prepared?.of.isLastPicture == false { prepared?.glance = nil }
    }

    private func isOfPinsNow(_ capture: Prepared?) -> Bool {
        capture?.of.isOf(Set(ink.map(\.id)), fresh: Set(newInk.map(\.id))) == true
    }

    /// Lets go of the capture, and stops its reading, which others wait for.
    func dropPrepared() {
        prepared?.packet.cancel()
        prepared = nil
    }

    /// Where the windows that `marks` are on stand now.
    func windowFrames(of marks: [Mark]) -> [CGWindowID: CGRect] {
        Dictionary(uniqueKeysWithValues: Set(inkWindows(of: marks).values).compactMap { id in windows.target(id: id).map { (id, $0.frame) } })
    }

    /// Tells `panel` about the window its pin, `mark`, is on, from the glance the pin's capture took.
    func learnWindow(under mark: Mark, for panel: LiveNotePopover) {
        let hasGlance = prepared?.glance != nil || prepared?.of.isLastPicture == true
        if !isOfPinsNow(prepared) || !hasGlance {
            prefetch(at: mark.livePin?.tip ?? LiveWindows.point(of: mark))
        }
        guard let glance = prepared?.glance else { return }
        Task { @MainActor [weak self, weak panel] in
            guard let glance = await glance.value, let self, let panel, self.note === panel, self.notePlace?.anchor == mark.id else { return }
            self.learn(glance.page, for: panel, on: mark.id)
        }
    }
}
