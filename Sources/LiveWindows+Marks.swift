import AppKit

extension LiveWindows {
    /// Shows on every window's marks what a tap where the pointer is would do.
    func preview(_ preview: LiveMarksLayer.Preview?) {
        marksLayers.forEach { $0.preview(preview) }
    }
}
