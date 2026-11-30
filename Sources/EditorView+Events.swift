import AppKit

extension EditorView {
    static func key(_ event: NSEvent) -> EditorCore.Key? {
        EditorCore.Key(keyCode: event.keyCode, characters: event.charactersIgnoringModifiers)
    }

    static func modifiers(_ event: NSEvent) -> EditorCore.Modifiers {
        EditorCore.Modifiers(eventFlags: event.modifierFlags.rawValue)
    }

    override func magnify(with event: NSEvent) {
        if let onZoomGesture { onZoomGesture(event) } else { super.magnify(with: event) }
    }

    override func smartMagnify(with event: NSEvent) {
        if let onZoomGesture { onZoomGesture(event) } else { super.smartMagnify(with: event) }
    }

    override func scrollWheel(with event: NSEvent) {
        if let onZoomGesture { onZoomGesture(event) } else { super.scrollWheel(with: event) }
    }
}
