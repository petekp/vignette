extension EditorCore.Input {
    /// The inputs after which a box or an arrow just drawn still takes a typed character as its note.
    /// A key decides for itself (`startsNote`).
    var keepsNoteMark: Bool {
        switch self {
        case .keyDown, .keyUp, .pointerMoved, .pointerExited, .modifiersChanged, .zoomChanged, .viewChanged, .tweaksChanged, .rescaled, .timerFired:
            return true
        default: return false
        }
    }

    /// The inputs that leave a hold of the arrow keys one undo step.
    var keepsNudge: Bool {
        switch self {
        case .keyDown(let key, _, _): return key.direction != nil
        case .keyUp, .pointerMoved, .pointerExited, .modifiersChanged, .zoomChanged, .viewChanged, .tweaksChanged, .rescaled, .timerFired: return true
        default: return false
        }
    }
}
