import Foundation

/// The steps that move files, which go on once `FolderWrites` has moved them, and what waits for
/// them meanwhile.
extension UndoTimeline {
    /// Files a step sent to the Trash. While they move, `gone` is empty.
    @MainActor
    final class Removal {
        fileprivate(set) var isMoving = true
        fileprivate(set) var gone: [Gone] = []
        /// What could be redone before the Delete, which comes back when none of its files went.
        var redoBefore: [Step] = []
        /// The column its cards were in.
        fileprivate let column: [ScreenshotKey]

        fileprivate init(column: [ScreenshotKey]) { self.column = column }
    }

    /// One Undo or Redo.
    @MainActor
    final class Run {
        var step: Step
        let redoing: Bool
        /// The editor when its key was pressed.
        let editor: EditorPlace?
        /// It could not run, so there is nothing to announce.
        var refused = false
        /// Its files took longer than `patience`, so a `late` step holds the place of the one that takes it back.
        fileprivate(set) var isLate = false
        /// The step that takes it back, once a late run has ended with something to take back.
        var back: Step?

        init(step: Step, redoing: Bool, editor: EditorPlace?) {
            (self.step, self.redoing, self.editor) = (step, redoing, editor)
        }
    }

    enum Waiting {
        /// A key, with the editor when it was pressed. `after` is the Delete it undoes,
        /// when that is what it waits for.
        case key(redo: Bool, editor: EditorPlace?, after: Removal?, number: Int)
        case step(Step)
    }

    // MARK: Waiting

    /// Keeps a key until files have moved, those of `removal` when it undoes that Delete.
    /// A key that waits again keeps its `number`, and with it the time it gives up.
    func wait(redo: Bool, over place: EditorPlace?, for removal: Removal? = nil, number: Int? = nil) {
        if number == nil { keysWaited += 1 }
        let own = number ?? keysWaited
        waiting.insert(.key(redo: redo, editor: place, after: removal, number: own), at: removal == nil ? waiting.count : 0)
        if number == nil { afterPatience { $0.giveUp(on: own) } }
    }

    /// Key `number` has waited too long for the person to expect it still. It goes with the keys pressed
    /// behind it, in one beep.
    private func giveUp(on number: Int) {
        let keys = waiting.compactMap { if case .key(_, _, _, let own) = $0 { own } else { nil } }
        guard keys.contains(number) else { return }
        waiting.removeAll { if case .key = $0 { true } else { false } }
        Log.write("[undo] gave up on \(keys.count) waiting: files are still moving")
        beep()
        runWaiting()
    }

    /// `run`'s files have not moved in time: the timeline goes on without it until they have.
    private func setAside(_ run: Run) {
        guard self.run === run else { return }
        Log.write("[undo] \(Self.title(run.step.name, redo: run.redoing)) is late: files are still moving")
        late = run
        run.isLate = true
        let place = Step(name: run.step.name, action: .late(run), editor: run.step.then, then: run.step.editor)
        if run.redoing { undoSteps.append(place) } else { redoSteps.append(place) }
        self.run = nil
        runWaiting()
    }

    /// `steps` with the place a late run held taken by the step that takes it back, or gone when nothing does.
    private func filled(_ steps: [Step]) -> [Step] {
        steps.compactMap { step in
            guard case .late(let run) = step.action, run !== late else { return step }
            return run.back
        }
    }

    private func afterPatience(_ body: @escaping (UndoTimeline) -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + patience) { [weak self] in
            MainActor.assumeIsolated { if let self { body(self) } }
        }
    }

    /// Files move one at a time, so a step that moves some can't run behind a late one. Neither can one
    /// that opens or closes a screenshot the late one is moving.
    func canRunNow(_ step: Step) -> Bool {
        if case .draw = step.action { !isMovedByLate(step) } else { late == nil }
    }

    func isMovedByLate(_ step: Step) -> Bool {
        guard let late else { return false }
        let moving = late.step.action.moves.map { current($0.key) }
        return [step.editor, step.then].compactMap { $0 }.contains { moving.contains(current($0.key)) }
    }

    /// Goes on with what waited, as far as it can.
    func runWaiting() {
        while run == nil, !busy, let first = waiting.first {
            if let ran = movedEditor {
                movedEditor = nil
                follow(from: ran.editor)
                continue
            }
            switch first {
            case .step(let step):
                waiting.removeFirst()
                add(step)
            case .key(_, let pressedOver, let removal?, _):
                guard !removal.isMoving else { return }
                waiting.removeFirst()
                // With no file gone, its cards are back already, which is what the key asked for.
                guard let index = undoSteps.lastIndex(where: { $0.puts(back: removal) }) else { continue }
                let step = undoSteps[index]
                undoSteps.removeSubrange(index...)
                begin(Run(step: step, redoing: false, editor: pressedOver))
            case .key(let redo, let pressedOver, nil, let number):
                waiting.removeFirst()
                guard isAsItWas(pressedOver, for: redo) else { beep(); continue }
                step(redo: redo, repeated: false, waited: number)
            }
        }
        if waiting.isEmpty { movedEditor = nil }
    }

    /// The editor shows what it did when a key was pressed over `place`, with no step made or taken
    /// back in it since.
    private func isAsItWas(_ place: EditorPlace?, for redo: Bool) -> Bool {
        guard let open = editor.open(), let place else { return editor.open() == nil && place == nil }
        return open.key == current(place.key) && open.undo == place.undo && (!redo || open.redo == place.redo)
    }

    /// A key's own step changed the editor from `before`. The keys pressed with it, over the same
    /// editor, go on from there.
    func follow(from before: EditorPlace?) {
        let now = editor.open()
        for index in waiting.indices {
            guard case .key(let redo, let place, let after, let number) = waiting[index], place == before else { return }
            waiting[index] = .key(redo: redo, editor: now, after: after, number: number)
        }
    }

    /// While keys or files wait, Cmd+Z, or with `redo` Shift+Cmd+Z, still acts at once on a step made
    /// in the editor since they began to: that step is the newest.
    func stepsEditorNow(redo: Bool) -> Bool {
        guard run != nil || !waiting.isEmpty, let open = editor.open(), let before = placeBeforeWaiting, current(before.key) == open.key else { return false }
        return redo ? open.redo > 0 && (open.undo, open.redo) != (before.undo, before.redo) : open.undo > before.undo
    }

    /// The editor as the last thing that waits, or the run, found it.
    private var placeBeforeWaiting: EditorPlace? {
        switch waiting.last {
        case .key(_, let place, _, _): place
        case .step(let step): step.editor.map { EditorPlace(key: $0.key, undo: $0.depth, redo: 0) }
        case nil: run?.editor
        }
    }

    /// The files of a Delete have moved, or could not.
    func settled(_ removal: Removal) {
        if removal.gone.isEmpty { drop(removal) }
        removal.redoBefore = []
        runWaiting()
    }

    /// Takes out the step of a Delete none of whose files went. What could be redone before it can be
    /// again, unless a step made since ended that.
    private func drop(_ removal: Removal) {
        waiting.removeAll { if case .step(let step) = $0 { step.puts(back: removal) } else { false } }
        guard let index = undoSteps.lastIndex(where: { $0.puts(back: removal) }) else { return }
        undoSteps.remove(at: index)
        if index == undoSteps.count { redoSteps = filled(removal.redoBefore) + redoSteps }
        else if case .putBack(let next, _) = undoSteps[index].action, next.isMoving { next.redoBefore = removal.redoBefore }
    }

    // MARK: Running a step

    func begin(_ run: Run) {
        self.run = run
        let step = run.step
        defer { if self.run === run { afterPatience { $0.setAside(run) } } }
        switch step.action {
        case .putBack(let removal, let column): putBack(removal.gone, column: column, in: run)
        case .trashAgain(let shots): trashAgain(shots.map(current), in: run)
        case .unstitch(let stitch, let pieces, let column): unstitch(stitch, pieces: pieces, column: column, in: run)
        case .restitch(let trashed, let pieces, let column): restitch(trashed, pieces: pieces, column: column, in: run)
        case .draw: end(run) { draw(step) }
        case .late: end(run) { refuse(step.name, "its files are still moving") }
        }
    }

    /// Carries out `change`, what is left of `run` once its files have moved, and ends the run.
    private func end(_ run: Run, _ change: () -> Void) {
        if late === run { late = nil }
        self.run = run
        let before = editor.open()?.key
        changing = true
        change()
        openAgain(after: run)
        changing = false
        if run.isLate { (undoSteps, redoSteps) = (filled(undoSteps), filled(redoSteps)) }
        if busy || editor.open()?.key != before { movedEditor = run }
        self.run = nil
        if !run.refused { announce(Self.title(run.step.name, redo: run.redoing)) }
        runWaiting()
    }

    /// A Delete that took the screenshot in the editor away brings it back there when undone, unless
    /// the person has opened or closed one since the key.
    private func openAgain(after run: Run) {
        if case .draw = run.step.action { return }
        guard !run.refused, let then = run.step.then, !busy else { return }
        let open = editor.open()?.key
        guard open != current(then.key), open == run.editor.map({ current($0.key) }) else { return }
        if let why = reopen(then) { log(run.step.name, "the editor", ["open \(current(then.key).name): \(why)"]) }
    }

    private func putBack(_ gone: [Gone], column: [ScreenshotKey], in run: Run) {
        moveBack(gone) { [self] back, failed in
            end(run) {
                guard !back.isEmpty else { return refuse(.moveToTrash, failed.joined(separator: "; ")) }
                log(.moveToTrash, "put back \(names(back))", failed)
                changeCards(deletes: true) { cards.putBack(back, column.map(current)) }
                record(.moveToTrash, .trashAgain(back))
            }
        }
    }

    private func trashAgain(_ shots: [Screenshot], in run: Run) {
        let column = columnBeforeMoves()
        moveToTrash(shots, column: column, deletes: true) { [self] removal in
            end(run) {
                guard !removal.gone.isEmpty else { return refuse(.moveToTrash, "none of \(names(shots)) is in the folder") }
                log(.moveToTrash, names(removal.gone.map(\.file.shot)), [])
                record(.moveToTrash, .putBack(removal, column: column))
            }
        }
    }

    /// The pieces' cards come back first, so the column never empties and closes between the two.
    private func unstitch(_ recorded: Screenshot, pieces recordedPieces: [Screenshot], column recordedColumn: [ScreenshotKey],
                          in run: Run) {
        let column = cards.column()
        let stitch = current(recorded)
        let pieces = recordedPieces.map(current).filter(files.exists)
        if !pieces.isEmpty { cards.putBack(pieces, recordedColumn.map(current)) }
        func finish(_ inTrash: Gone?) {
            end(run) {
                guard let inTrash else {
                    let why = "\(stitch.url.lastPathComponent) \(files.exists(stitch) ? "did not move to the Trash" : "is not in the folder")"
                    guard !pieces.isEmpty else { return refuse(.stitch, why) }
                    return log(.stitch, "put back the cards of \(names(pieces))", [why])
                }
                log(.stitch, "moved \(stitch.url.lastPathComponent) to the Trash" + (pieces.isEmpty ? "" : ", put back the cards of \(names(pieces))"), [])
                record(.stitch, .restitch(trashed: inTrash, pieces: pieces, column: column))
            }
        }
        guard files.exists(stitch) else { return finish(nil) }
        moveToTrash([stitch], column: column, deletes: false) { finish($0.gone.first) }
    }

    private func restitch(_ trashed: Gone, pieces recordedPieces: [Screenshot], column recordedColumn: [ScreenshotKey], in run: Run) {
        moveBack([trashed]) { [self] back, failed in
            end(run) {
                let column = cards.column()
                guard let stitch = back.first else { return refuse(.stitch, failed.joined(separator: "; ")) }
                cards.putBack(back, recordedColumn.map(current))
                let shown = Set(cards.column())
                let pieces = recordedPieces.map(current).filter { shown.contains($0.key) }
                if !pieces.isEmpty { cards.takeOut(pieces) }
                log(.stitch, "put back \(stitch.url.lastPathComponent)", [])
                record(.stitch, .unstitch(stitch: stitch, pieces: pieces, column: column))
            }
        }
    }

    // MARK: Files

    /// The open stack's column, with the cards whose files are still moving at the places they had:
    /// a file that stays brings its card back among these.
    func columnBeforeMoves() -> [ScreenshotKey] {
        var column = cards.column()
        guard !column.isEmpty, let lastRemoval, lastRemoval.isMoving else { return column }
        let was = lastRemoval.column.map(current)
        for key in was where !column.contains(key) { column.insert(key, at: Self.place(of: key, in: was, among: column)) }
        return column
    }

    /// Each drawing is read before its file goes, since the drawing is forgotten once the file has
    /// left. A file that stays has its card, if `column` had one, brought back.
    @discardableResult
    func moveToTrash(_ shots: [Screenshot], column: [ScreenshotKey], deletes: Bool, then: @escaping (Removal) -> Void) -> Removal {
        var saved: [ScreenshotKey: Drawings.Saved] = [:]
        for shot in shots { saved[shot.key] = files.saved(shot) }
        let removal = Removal(column: column)
        lastRemoval = removal
        changeCards(deletes: deletes) {
            files.trash(shots) { [self, saved] trashed, failed in
                removal.gone = trashed.map { Gone(file: $0, saved: saved[$0.shot.key]) }
                removal.isMoving = false
                let staying = failed.filter { column.contains($0.key) }.map(current).filter(files.exists)
                if !staying.isEmpty { changeCards(deletes: deletes) { cards.bringBack(staying, column.map(current)) } }
                then(removal)
            }
        }
        return removal
    }

    /// Each drawing is written before its file comes back, so quitting partway leaves no file without its own.
    private func moveBack(_ gone: [Gone], then: @escaping (_ back: [Screenshot], _ failed: [String]) -> Void) {
        for item in gone { if let saved = item.saved { files.restore(saved) } }
        files.putBack(gone.map(\.file)) { [files] back, failed in
            let keys = Set(back.map(\.key))
            for item in gone { if let saved = item.saved { files.settle(saved, keys.contains(item.file.shot.key)) } }
            then(back, failed)
        }
    }
}

private extension UndoTimeline.Action {
    /// The files it moves.
    @MainActor
    var moves: [Screenshot] {
        switch self {
        case .putBack(let removal, _): removal.gone.map(\.file.shot)
        case .trashAgain(let shots): shots
        case .unstitch(let stitch, _, _): [stitch]
        case .restitch(let trashed, _, _): [trashed.file.shot]
        case .draw, .late: []
        }
    }
}

private extension UndoTimeline.Step {
    @MainActor
    func puts(back removal: UndoTimeline.Removal) -> Bool {
        if case .putBack(let own, _) = action { own === removal } else { false }
    }
}
