import AppKit

extension LiveWindows {
    /// Shows the answer's mark `picked` in the person's colour (`LiveMarksLayer.preview`).
    func preview(_ picked: Mark.ID?) {
        marksLayers.forEach { $0.preview(picked) }
    }

    /// Writes the comment on a pin (`LivePin.words`).
    func write(_ words: String, on id: Mark.ID) {
        changeMark(id) { $0.livePin?.words = words }
    }
}
