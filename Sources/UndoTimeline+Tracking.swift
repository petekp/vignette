import Foundation

/// Which file each step is about. A name can belong to one file and then to another, so a step holds
/// the file itself, and only the file knows its name.
extension UndoTimeline {
    /// A screenshot file a step was recorded for, whatever its name is now.
    @MainActor
    final class TrackedFile {
        /// Its name in the folder now, or in the Trash the one it had when it went and comes back to.
        fileprivate(set) var key: ScreenshotKey
        /// How many steps its history held to undo when it last left the editor. A file keeps at most
        /// `EditorHistory.maxSteps`, dropping the oldest, so one that opens with fewer moves every depth
        /// recorded for it down by as many.
        var leftAt: Int?
        /// What it was when it was stitched, or when it last went to the Trash, which tells it from another
        /// file at its name.
        fileprivate var lastSeenAs: FileIdentity?
        var shot: Screenshot { Screenshot(key: key) }

        fileprivate init(_ key: ScreenshotKey) { self.key = key }
    }

    /// A screenshot in the editor at one point in the timeline: how many of its history's steps
    /// there were to undo then, and its size and date.
    struct Shown {
        let file: TrackedFile
        var depth: Int
        let identity: FileIdentity?
    }

    /// The file open in the editor, and how many steps its history holds to undo and to redo.
    struct EditorState: Equatable {
        let file: TrackedFile
        let undo: Int
        let redo: Int

        static func == (a: EditorState, b: EditorState) -> Bool { a.file === b.file && a.undo == b.undo && a.redo == b.redo }
    }

    var open: EditorState? {
        editor.open().map { place in
            // The screenshot in the editor can be in the Trash while another file has its name.
            let file = inEditor?.key == place.key ? inEditor : nil
            return EditorState(file: file ?? self.file(named: place.key), undo: place.undo, redo: place.redo)
        }
    }

    func shown(_ open: EditorState) -> Shown {
        Shown(file: open.file, depth: open.undo, identity: files.identity(open.file.shot))
    }

    /// The file in the folder by the name `key` now.
    func file(named key: ScreenshotKey) -> TrackedFile { known(key) ?? newFile(key) }

    /// The file the timeline has met by the name `key`, which is at `place` in the folder. One that
    /// Finder put back from the Trash is met again here.
    private func known(_ key: ScreenshotKey, at place: ScreenshotKey? = nil) -> TrackedFile? {
        if let file = inFolder[key] { return file }
        guard let back = inTrash.first(where: { $0.key == key && isStill($0, at: place ?? key) }) else { return nil }
        inTrash.removeAll { $0 === back }
        inFolder[key] = back
        return back
    }

    /// The file at `place` is `file` as it went to the Trash.
    private func isStill(_ file: TrackedFile, at place: ScreenshotKey) -> Bool {
        let shot = Screenshot(key: place)
        return file.lastSeenAs != nil && files.exists(shot) && files.identity(shot) == file.lastSeenAs
    }

    /// A file just written by a name that was free.
    func newFile(_ key: ScreenshotKey) -> TrackedFile {
        let file = TrackedFile(key)
        inFolder[key] = file
        return file
    }

    /// A stitched file just written.
    func newStitch(_ key: ScreenshotKey) -> TrackedFile {
        let file = newFile(key)
        file.lastSeenAs = files.identity(file.shot)
        return file
    }

    /// The name `file` had is still its own, and not another file's.
    func hasItsName(_ file: TrackedFile) -> Bool { known(file.key) === file }

    func isInFolder(_ file: TrackedFile) -> Bool { hasItsName(file) && files.exists(file.shot) }

    /// Why `file` is not at its name as it was when it was stitched or last went to the Trash, or nil when it is.
    func whyLost(_ file: TrackedFile) -> String? { whyLost(file, since: file.lastSeenAs) }

    /// Why `file` is not at its name as it was at `identity`, or nil when it is. An unknown identity counts as unchanged.
    func whyLost(_ file: TrackedFile, since identity: FileIdentity?) -> String? {
        guard isInFolder(file) else { return "\(file.key.name) is not in the folder" }
        guard identity == nil || files.identity(file.shot) == identity else { return "\(file.key.name) has changed since" }
        return nil
    }

    /// The names of the files of `column`, without those whose name another file has now.
    func keys(_ column: [TrackedFile]) -> [ScreenshotKey] {
        column.filter { known($0.key) == nil || hasItsName($0) }.map(\.key)
    }

    /// Files renamed in the folder, in the order they were. A rename can be heard late, once the file
    /// it was of has another name again, or once another file came back to the old name.
    func rename(_ pairs: [(from: ScreenshotKey, to: ScreenshotKey)]) {
        for (old, new) in pairs where old != new {
            let file = known(old, at: new)
            let heardLate = file.map { isStill($0, at: old) } == true || inFolder[new].map { isStill($0, at: new) } == true
            if heardLate { continue }
            inFolder[old] = nil
            inFolder[new] = file
            (file ?? returning.first { $0.key == old })?.key = new
        }
    }

    /// `file` went to the Trash as `name`. A rename heard while it moved was of another file.
    func went(_ file: TrackedFile, as name: ScreenshotKey, _ identity: FileIdentity?) {
        if inFolder[file.key] === file { inFolder[file.key] = nil }
        (file.key, file.lastSeenAs) = (name, identity)
        inTrash.append(file)
    }

    /// The move of `file` out of the Trash to `name` is over. When it came back, a rename heard meanwhile
    /// was its own only if it is no longer there.
    func returned(_ file: TrackedFile, to name: ScreenshotKey, cameBack: Bool) {
        returning.removeAll { $0 === file }
        guard cameBack else {
            if inFolder[file.key] !== file { file.key = name }
            return
        }
        inTrash.removeAll { $0 === file }
        if isStill(file, at: name) { file.key = name }
        inFolder[file.key] = file
    }
}
