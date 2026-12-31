import SwiftUI

extension SendOverlay {
    /// Draws the notice once, out of sight. The first one takes about four frames to build, and would hold up a sent comment's pins
    /// on their way to its card.
    static func warmUp() {
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 200, height: 125), styleMask: .borderless, backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        for state in [SendNotice.State.inGrace, .sending] {
            let grace = state == .inGrace ? SendNotice.Grace(deadline: ProcessInfo.processInfo.systemUptime + 1, length: 1) : nil
            let notice = SendNotice(request: "", client: .claude, sessionTitle: "A session", state: state, grace: grace)
            window.contentView = NSHostingView(rootView: SendOverlay(notice: notice, corner: 8, onUnsend: {}, onOverControl: { _ in }))
            window.contentView?.layoutSubtreeIfNeeded()
            window.contentView?.displayIfNeeded()
        }
    }
}
