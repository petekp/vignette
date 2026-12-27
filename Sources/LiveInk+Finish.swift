import AppKit

/// How marks leave once their ask is over.
extension LiveInk {
    /// Shows marks the ask has set leaving (`LiveAsks.finishing`) going, and removes them once they have.
    func finish(_ ids: Set<Mark.ID>, _ how: LiveMarksLayer.Finish) {
        Log.write("[live-ink] \(how) marks=\(ids.count)")
        showMarks()
        let leaving = ids.subtracting(flying)
        guard !leaving.isEmpty else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + LiveMarksLayer.finishDuration(how)) { [weak self] in self?.finished(leaving) }
    }

    /// Marks that were leaving have gone.
    func finished(_ ids: Set<Mark.ID>) {
        let effects = asks.reduce(.finished(ids))
        guard !effects.isEmpty else { return }
        run(effects)
        showMarks()
        closeEmpty(fade: 0)
    }

    var finishing: [Mark.ID: LiveMarksLayer.Finish] { asks.finishing.filter { !flying.contains($0.key) } }
}
