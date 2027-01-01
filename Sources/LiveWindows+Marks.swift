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
        fitMarks(window)
    }

    /// Draws pin `id` where it is now, and says whether its note moved.
    func draw(_ id: Mark.ID, look: LiveBoxLook, noteBehind behind: CGVector, markStyle: MarkStyle) -> Bool {
        guard let (mark, window) = placed(id) else { return false }
        return window.overlay.marks.put(mark, look: look, noteBehind: behind, markStyle: markStyle)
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
                let extent = reach ?? drawnExtent?(window.pins[index].mark)
                guard extent != window.pins[index].extent else { continue }
                window.pins[index].extent = extent
                fitOverlay(window)
            }
        }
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
