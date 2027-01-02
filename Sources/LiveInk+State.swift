import AppKit

// MARK: `[state]`

extension LiveInk {
    var stateJSON: [String: Any] {
        [
            "on": isOn,
            "inking": isInking,
            "gelClears": Self.gelWarmth.clears,
            "chord": chord?.isHeld ?? false,
            "listening": isListening,
            "surfaces": surfaces.map { surface -> [String: Any] in
                [
                    "frame": StateReport.topLeft(surface.overlay.frame, primaryHeight: StateReport.primaryHeight),
                    "activeSpace": surface.overlay.isOnActiveSpace,
                    "marks": surface.marks.count,
                ]
            },
            "marks": marks.map { mark -> [String: Any] in
                let frame = { [answerSizes] (mark: Mark) -> [Int] in
                    let extent = mark.shapeExtent ?? LiveAnswerLayout.noteBox(mark, sizes: answerSizes)
                    return extent.map { [$0.minX, $0.minY, $0.width, $0.height].map { Int($0.rounded()) } } ?? []
                }
                return ["id": mark.id.uuidString, "type": mark.kind.rawValue, "frame": frame(mark), "drawn": frame(drawn(mark)), "agent": mark.agent,
                        "shown": shownMarks.contains { $0.id == mark.id }, "window": windows.window(of: mark.id).map { Int($0) } ?? NSNull()]
            },
            "windows": windows.stateJSON,
            "new": newInk.count,
            "pins": pinsJSON,
            "box": boxesJSON,
            "veil": veil.stateJSON ?? NSNull(),
            "steps": stepsLeft,
            "focus": focusRun.map { run -> Any in
                ["stop": run.index + 1, "stops": run.stops.count, "zoom": run.stops.indices.contains(run.index) && run.stops[run.index].first?.focus?.zoom == true]
            } ?? NSNull(),
            "note": note?.globalFrame.map { [$0.minX, $0.minY, $0.width, $0.height].map { Int($0.rounded()) } } ?? NSNull(),
            "noteKeys": note?.hasKeys ?? false,
            "keyTap": keyTap?.fieldTakesKeys == true,
            "noteSessions": note?.sessionCount ?? NSNull(),
            "noteTargetSession": note?.target.session?.id ?? NSNull(),
            "noteShown": note?.isShown ?? false,
            "reply": asks.newest.flatMap(shownReply(of:)).map { [$0.note.minX, $0.note.minY, $0.note.width, $0.note.height].map { Int($0.rounded()) } } ?? NSNull(),
            "actions": newestPanel.map { panel -> Any in
                panel.buttons.map { ["title": $0.title, "frame": [$0.frame.minX, $0.frame.minY, $0.frame.width, $0.frame.height].map { Int($0.rounded()) }] }
            } ?? NSNull(),
            "replyField": newestPanel?.fieldFrame.map { [$0.minX, $0.minY, $0.width, $0.height].map { Int($0.rounded()) } } ?? NSNull(),
            "replyCancel": newestPanel?.cancelFrame.map { [$0.minX, $0.minY, $0.width, $0.height].map { Int($0.rounded()) } } ?? NSNull(),
            "dismiss": dismissButton.map { button -> Any in StateReport.topLeft(button.frame, primaryHeight: StateReport.primaryHeight) } ?? NSNull(),
            "noteTarget": note.map { panel -> Any in panel.target.responder.map { "responder \($0.rawValue)" } ?? "session" } ?? NSNull(),
            "responders": responders.stateJSON,
            "pair": Settings.shared.data.liveInkChordChoice.glyphs,
            "escape": (escapeRepeats == nil ? LiveEscape.next(escapeSnapshot)?.rawValue : nil) ?? NSNull(),
            "escapeHeld": escapeKey != nil,
            "undoHeld": undo.key != nil,
            "undoSteps": undo.history.count(inSight: undoSight),
            "escapeAfterRelease": escapeAfterRelease != nil,
            "ask": asks.newest.map(\.stateJSON) ?? NSNull(),
            "asks": asks.asks.map(\.stateJSON),
            "queued": asks.queued.count,
        ]
    }

    /// The buttons of the newest answer that has them.
    private var newestPanel: LiveAnswerActions? {
        asks.asks.reversed().lazy.compactMap { self.actionsPanels[$0.id] }.first
    }
}
