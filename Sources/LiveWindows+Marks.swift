import AppKit

extension LiveWindows {
    func preview(_ picked: Mark.ID?) {
        marksLayers.forEach { $0.preview(picked) }
    }

    func write(_ words: String, on id: Mark.ID) {
        changeMark(id) { $0.livePin?.words = words }
    }

    /// Pin `id` in points from its window's top left, and that window.
    func placed(_ id: Mark.ID) -> (mark: Mark, window: Tracked)? {
        for window in windows.values {
            if let pin = window.pins.first(where: { $0.mark.id == id }) { return (pin.mark, window) }
        }
        return nil
    }

    /// Puts pin `id` at `place`, in points from its window's top left.
    func put(_ id: Mark.ID, at place: Pin.Place, markStyle: MarkStyle) {
        guard let window = placed(id)?.window else { return }
        changeMark(id) { $0.put(at: place, markStyle: markStyle) }
        for index in window.pins.indices where window.pins[index].mark.id == id { window.pins[index].drawnAt = nil }
        fitMarks(window)
    }

    /// Draws pin `id` as it looks now, and says whether its note moved.
    func draw(_ id: Mark.ID, look: LiveBoxLook, noteBehind behind: CGVector, markStyle: MarkStyle) -> Bool {
        for window in windows.values {
            guard let pin = window.pins.first(where: { $0.mark.id == id }) else { continue }
            return window.overlay.marks.put(pin.drawn, look: look, noteBehind: behind, markStyle: markStyle)
        }
        return false
    }

    /// Has pin `id` drawn at `place`, in points from its window's top left, or with nil at its own place, which stays the same.
    func draw(_ id: Mark.ID, at place: Pin.Place?) {
        for window in windows.values {
            for index in window.pins.indices where window.pins[index].mark.id == id {
                window.pins[index].drawnAt = place
                window.pins[index].extent = drawnExtent?(window.pins[index].drawn)
                fitMarks(window)
                fitOverlay(window)
            }
        }
    }

    /// Where pin `id` is drawn, in points from its window's top left.
    func drawnPlace(of id: Mark.ID) -> Pin.Place? {
        placed(id).flatMap { _, window in window.pins.first { $0.mark.id == id } }.flatMap { $0.drawnAt ?? $0.mark.livePin?.place }
    }

    /// Pin `id` where it is drawn, in global top-left points.
    func drawnMark(_ id: Mark.ID) -> Mark? {
        placed(id).flatMap { _, window in
            window.pins.first { $0.mark.id == id }.map { Self.translated($0.drawn, by: CGVector(dx: window.frame.minX, dy: window.frame.minY)) }
        }
    }

    var stateJSON: [[String: Any]] {
        windows.values.sorted { $0.id < $1.id }.map { window in
            [
                "id": Int(window.id),
                "app": window.app ?? NSNull(),
                "frame": [window.frame.minX, window.frame.minY, window.frame.width, window.frame.height].map { Int($0.rounded()) },
                "onScreen": window.onScreen,
                "overlay": StateReport.topLeft(window.overlay.frame, primaryHeight: StateReport.primaryHeight),
                "reorders": window.reorders,
                "marks": window.pins.count,
            ]
        }
    }

    /// Has the overlay cover `reach`, in points from the window's top left, so that it keeps its frame while pin `id` moves in
    /// there. With nil it covers the pin where it is.
    func makeRoom(for id: Mark.ID, reach: CGRect?) {
        for window in windows.values {
            for index in window.pins.indices where window.pins[index].mark.id == id {
                let extent = reach ?? drawnExtent?(window.pins[index].drawn)
                guard extent != window.pins[index].extent else { continue }
                window.pins[index].extent = extent
                fitOverlay(window)
            }
        }
    }
}

extension LiveWindows.Placed {
    /// The mark where it is drawn.
    @MainActor var drawn: Mark {
        guard let drawnAt else { return mark }
        var drawn = mark
        drawn.put(at: drawnAt, markStyle: Settings.shared.data.ui.markStyle)
        return drawn
    }
}

extension Mark {
    /// Puts the pin it carries at `place`.
    mutating func put(at place: Pin.Place, markStyle: MarkStyle) {
        guard let pin = livePin?.put(at: place) else { return }
        geometry = Mark(pin, markStyle: markStyle).geometry
        livePin = pin
    }
}
