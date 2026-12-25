extension EditorCore {
    static func zoomRequest(for character: Character) -> ZoomRequest? {
        switch character {
        case "=", "+": return .zoomIn
        case "-": return .zoomOut
        case "0": return .fit
        default: return nil
        }
    }
}
