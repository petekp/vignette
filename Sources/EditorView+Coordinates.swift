import AppKit

extension EditorView {
    /// Screen pt per image px.
    var zoom: CGFloat {
        let width = CGFloat(core.drawing.pixels.width)
        return width > 0 ? placedPicture.width / width : 0
    }

    var toView: CGAffineTransform {
        CGAffineTransform(a: zoom, b: 0, c: 0, d: zoom, tx: placedPicture.minX, ty: placedPicture.minY)
    }

    func viewPoint(forImagePoint point: CGPoint) -> CGPoint { point.applying(toView) }

    func imagePoint(forViewPoint point: CGPoint) -> CGPoint {
        guard zoom > 0 else { return point }
        return CGPoint(x: (point.x - placedPicture.minX) / zoom, y: (point.y - placedPicture.minY) / zoom)
    }

    func pointer(_ event: NSEvent) -> EditorCore.Pointer {
        EditorCore.Pointer(location: imagePoint(forViewPoint: convert(event.locationInWindow, from: nil)),
                           modifiers: Self.modifiers(event), time: event.timestamp)
    }

    /// Whether the pointer is over the view with no other window over it there, such as the popover.
    var pointerIsInside: Bool {
        guard let window, window.isVisible else { return false }
        return bounds.contains(convert(window.mouseLocationOutsideOfEventStream, from: nil))
            && NSWindow.windowNumber(at: NSEvent.mouseLocation, belowWindowWithWindowNumber: 0) == window.windowNumber
    }

    /// Where the pointer is over the picture now, for a picture that moved under it: a move to its place,
    /// or an exit once it is off the view or over another window.
    /// Nil while a press is held, whose drags say where it is.
    func pointerOverMovedPicture() -> EditorCore.Input? {
        guard core.gesture == nil, NSEvent.pressedMouseButtons == 0, let window, window.isVisible else { return nil }
        guard pointerIsInside else { return .pointerExited }
        let at = convert(window.mouseLocationOutsideOfEventStream, from: nil)
        return .pointerMoved(EditorCore.Pointer(location: imagePoint(forViewPoint: at),
                                                modifiers: EditorCore.Modifiers(eventFlags: NSEvent.modifierFlags.rawValue)))
    }
}
