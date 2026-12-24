import AppKit
import SwiftUI

/// Where the bar and its message box are drawn, for what keeps clear of them. The panel is larger than the
/// bar, and clear round it.
extension AnnotatorToolbar {
    enum DrawnPart {
        case bar, messageBox
    }

    /// The bar, and the message box with the target in its top row while they reach out of it, on the screen.
    /// Empty while the bar is down.
    var drawnFrames: [NSRect] {
        guard model.shown, let bar = drawn[.bar] else { return [] }
        let reachesOut = [drawn[.messageBox], targetFrame].compactMap { $0 }.filter { !bar.insetBy(dx: -0.5, dy: -0.5).contains($0) }
        return ([bar] + reachesOut).map(onScreen)
    }

    /// `frame` in the hosting view, y down, on the screen.
    private func onScreen(_ frame: CGRect) -> NSRect {
        let local = barView.isFlipped ? frame : CGRect(x: frame.minX, y: barView.bounds.height - frame.maxY, width: frame.width, height: frame.height)
        return panel.convertToScreen(barView.convert(local, to: nil))
    }
}

/// Tells the toolbar where a part of it is drawn, at every step as it moves.
struct ReportsDrawnFrame: ViewModifier {
    let report: (CGRect) -> Void

    func body(content: Content) -> some View {
        content.onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { report($0) }
    }
}
