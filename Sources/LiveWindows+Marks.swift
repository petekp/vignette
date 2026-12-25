import AppKit

extension LiveWindows {
    func preview(_ picked: Mark.ID?) {
        marksLayers.forEach { $0.preview(picked) }
    }

    func write(_ words: String, on id: Mark.ID) {
        changeMark(id) { $0.livePin?.words = words }
    }
}
