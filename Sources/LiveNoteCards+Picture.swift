import Foundation

extension LiveNoteCards {
    /// Draws the pins of `note` on its card's file, `url`, or nothing for a note that brings its picture.
    func render(_ drawing: Drawing, of note: LiveInk.NoteCard, at url: URL) -> PendingRendering? {
        guard note.picture == nil else { return nil }
        let ui = Settings.shared.data.ui
        return RenderingQueue.shared.render(drawing, imageAt: url, output: .request, style: ui.textStyle, markStyle: ui.markStyle, layout: .picture)
    }

    /// What the session of `leaving` is sent, or nil when its pins could not be drawn.
    func picture(of leaving: Leaving, done: @escaping (ScreenshotRequests.Picture?) -> Void) {
        guard let rendering = leaving.rendering else { return done(leaving.note.picture.map { .drawing(png: $0) }) }
        rendering.whenDone { [weak self] in done(self?.picture(of: leaving, from: $0)) }
    }

    /// `picture(of:done:)` for a quit, which waits for it on the main thread.
    func picture(of leaving: Leaving, waitingUpTo limit: TimeInterval) -> ScreenshotRequests.Picture? {
        guard let rendering = leaving.rendering else { return leaving.note.picture.map { .drawing(png: $0) } }
        return rendering.wait(timeout: max(limit, 0)).flatMap { picture(of: leaving, from: $0) }
    }

    private func picture(of leaving: Leaving, from output: PendingRendering.Output) -> ScreenshotRequests.Picture? {
        if let failure = output.failure { Log.write("[live-ink] error \(failure.code.rawValue) note card: \(failure)") }
        guard output.failure == nil, let png = output.png else { return nil }
        return .drawing(png: png, pins: leaving.drawing.pins, base: output.base)
    }
}
