import Foundation

extension LiveNoteCards {
    /// What `note`'s session is sent, or nil when its pins could not be drawn.
    func picture(of drawing: Drawing, _ note: LiveInk.NoteCard, at url: URL, done: @escaping (ScreenshotRequests.Picture?) -> Void) {
        if let png = note.picture { return done(.drawing(png: png)) }
        let ui = Settings.shared.data.ui
        RenderingQueue.shared.render(drawing, imageAt: url, output: .request, style: ui.textStyle, markStyle: ui.markStyle, layout: .picture)
            .whenDone { output in
                if let failure = output.failure { Log.write("[live-ink] error \(failure.code.rawValue) note card: \(failure)") }
                done(output.failure == nil ? output.png.map { .drawing(png: $0, pins: drawing.pins, base: output.base) } : nil)
            }
    }
}
