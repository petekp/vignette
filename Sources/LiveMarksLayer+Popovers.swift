import AppKit

extension LiveMarksLayer {
    /// Keeps the replies and the note on the screen after the marks moved with their window.
    func keepPopoversOnScreen() {
        for (id, record) in drawn where !record.finished {
            popovers[id]?.keepOnScreen { [weak self] in self?.pinFrames(except: record.mark?.popover?.anchor) ?? [] }
        }
        guard let note else { return }
        note.panel.keepOnScreen { [weak self] in self?.pinFrames(except: note.place.anchor) ?? [] }
    }

    /// Holds an open comment or a reply.
    var holdsPopover: Bool { note != nil || !popovers.isEmpty }

    /// Fades out the replies and the note that one of `frames` lies over, in global top-left points, and brings them back
    /// (`HangingPopover.hide`). With `keepingHidden`, one that is out stays out.
    func hidePopovers(under frames: [CGRect], keepingHidden: Bool, now: CFTimeInterval) {
        for popover in popovers.values { popover.hide(under: frames, keepingHidden: keepingHidden, now: now) }
        note?.panel.hide(under: frames, keepingHidden: keepingHidden, now: now)
    }

    /// A key went to the app at `now`, which may open its list again.
    func keepPopoversHidden(from now: CFTimeInterval) { hidePopovers(under: [], keepingHidden: true, now: now) }

    /// The teardrop of every pin drawn here but `anchor`, and the area `anchor` marks, which a popover beside it
    /// keeps clear of, in global top-left points.
    private func pinFrames(except anchor: Mark.ID?) -> [CGRect] {
        guard let host, let hostLayer = host.layer, let window = host.window, let style = markStyle?.pin else { return [] }
        return drawn.compactMap { id, record in
            guard let pin = record.mark?.livePin, let frame = id == anchor ? pin.area : pin.square(style) else { return nil }
            return StateReport.flipped(window.convertToScreen(host.convert(record.holder.convert(frame, to: hostLayer), to: nil)))
        }
    }
}
