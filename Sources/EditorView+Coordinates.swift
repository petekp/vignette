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

    /// Where the pointer is over the picture now, for a picture that moved under it: a move to its place,
    /// or an exit once the view no longer holds it. Nil while a press is held, whose drags say where it is.
    func pointerOverMovedPicture() -> EditorCore.Input? {
        guard core.gesture == nil, NSEvent.pressedMouseButtons == 0, let window, window.isVisible else { return nil }
        let at = convert(window.mouseLocationOutsideOfEventStream, from: nil)
        guard bounds.contains(at) else { return .pointerExited }
        return .pointerMoved(EditorCore.Pointer(location: imagePoint(forViewPoint: at),
                                                modifiers: EditorCore.Modifiers(eventFlags: NSEvent.modifierFlags.rawValue)))
    }
}
