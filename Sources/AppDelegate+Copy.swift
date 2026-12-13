import AppKit

// MARK: Copy, Done and Cmd+C

extension AppDelegate {
    func copyPaths(_ shots: [Screenshot]) {
        guard !shots.isEmpty else { Commands.error("paths", .missingFile, "nothing selected"); return }
        Clipboard.copyText(Clipboard.pathsText(shots.map(\.url)))
        Commands.ok("paths", shots.map(\.url.lastPathComponent).joined(separator: ", "))
        thumbnail.showCopied(shots, label: "Copied Path")
    }

    /// Copy on a card and in the strip (`copy-annotated`): each card's drawing as it is now, without its resolved pins, rendered and written
    /// beside its screenshot, and the original file for a card without one. The clipboard takes them at once, with each rendering
    /// promised as Done's is. The renderings run in card order, ahead of any that has not started, an earlier copy's too. The
    /// command answers, and the cards say Copied, once every rendering is written; a card whose rendering failed says Not copied
    /// instead.
    func copyAnnotated(_ shots: [Screenshot]) {
        let ui = settings.data.ui, style = ui.textStyle
        let current = shots.map { ($0, drawings.current(of: $0.key, style: style)) }
        let parts = Clipboard.copyDrawings(current, ui: ui)
        PendingRendering.whenAllDone(parts.compactMap(\.rendering)) { [weak self] in self?.finishCopyAnnotated(parts) }
    }

    private func finishCopyAnnotated(_ parts: [Clipboard.Copy]) {
        var urls: [URL] = [], failed = false
        for part in parts {
            let shot = part.shot
            guard let rendering = part.rendering else { urls.append(shot.url); continue }
            let output = rendering.wait(timeout: 0)
            if let file = output?.file { urls.append(file); continue }
            let failure = output?.failure ?? .writeFailed("no rendering")
            Commands.error("copy-annotated", failure.code, "\(shot.url.lastPathComponent): \(failure)")
            thumbnail.showNotCopied(shot, reason: failure.reason)
            failed = true
        }
        guard !failed else { return }
        let drawn = parts.filter { $0.rendering != nil }.count
        Commands.ok("copy-annotated", "files=\(RenderingQueue.paths(urls)); \(drawn) with annotations")
        thumbnail.showCopied(parts.map(\.shot))
    }

    /// Done: the rendering goes on the clipboard at once as a promise and the card goes home; the
    /// file is written when the rendering finishes. With nothing drawn, the original file is copied.
    func finishAnnotation(_ shot: Screenshot, _ drawing: Drawing) {
        copyRendering(of: drawing, shot: shot, verb: "done", in: annotator.opening)
        // Quick annotate: the drawing was the point; nothing comes back.
        if settings.data.quickAnnotate { Log.write("[annotate] quick close") }
        thumbnail.annotationFinished(quick: settings.data.quickAnnotate)
    }

    /// Cmd+C in the editor with nothing selected: the same clipboard Done gives, and the editor stays open.
    func copyDrawing(_ drawing: Drawing, of shot: Screenshot) {
        copyRendering(of: drawing, shot: shot, verb: "copied", in: annotator.opening)
    }

    /// The annotated file on the clipboard as a file, an image, and its path as text, so a terminal
    /// pastes the path and a chat app pastes the image. The text carries the pins' words after the
    /// path. The file is promised, so nothing waits for the rendering but a paste that comes before
    /// it, and the rendering goes ahead of any that has not started, a Copy on a card's too. `verb`
    /// names the moment in the log line. Resolved pins are left out. The rendering, or nil when the
    /// original file was copied.
    @discardableResult
    func copyRendering(of drawing: Drawing, shot: Screenshot, verb: String, in opening: Opening?) -> PendingRendering? {
        let name = shot.url.lastPathComponent
        let copies = Clipboard.copyDrawings([(shot, drawing)], ui: settings.data.ui)
        guard let rendering = copies.first?.rendering else {
            Log.write("[annotate] \(verb) \(name) nothing drawn, original copied")
            return nil
        }
        rendering.whenDone { [weak self] output in
            guard let self else { return }
            if let failure = output.failure {
                Log.write("[annotate] error \(failure.code.rawValue) \(name): \(failure)")
                // The clipboard took its promise back; the card must not say otherwise.
                thumbnail.showNotCopied(shot, reason: failure.reason, in: opening)
            } else if let file = output.file, let png = output.png {
                Log.write("[annotate] \(verb) files=\(RenderingQueue.paths([file])) \(png.count) bytes, copied")
            }
        }
        return rendering
    }
}
