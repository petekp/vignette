import AppKit

// MARK: What a click lands on

extension LiveInk {
    enum Hit {
        case unsent(LivePins.Entry)
        case sent
        /// An answer's shape, from a click on it or on its label.
        case answer(Mark)
    }

    /// What a click at `point` lands on, among the marks that show there and on the screen's surface.
    func hit(at point: CGPoint) -> Hit? {
        let showing = LiveWindows.windows(showingAt: point)
        let onSurface = surfacesInSight.first { $0.overlay.globalFrame.contains(point) }?.marks ?? []
        let marks = windows.marks.filter { $0.shown && showing.contains($0.window) }.map { drawn($0.mark) } + onSurface
        let markStyle = Settings.shared.data.ui.markStyle
        if let index = Self.pinHit(at: point, in: marks, markStyle: markStyle) {
            return pins.entry(marks[index].id).map(Hit.unsent) ?? .sent
        }
        let answers = marks.filter { $0.agent && $0.focus == nil && $0.popover == nil && asks.isAnswer($0.id) }
        let sizes = answerSizes
        guard let index = Self.answerHit(at: point, in: answers, markStyle: markStyle, noteBox: { LiveAnswerLayout.noteBox($0, sizes: sizes) })
        else { return nil }
        return shape(named: answers[index], among: answers).map(Hit.answer)
    }

    /// The shape a label names, or the mark itself when it is one.
    private func shape(named mark: Mark, among answers: [Mark]) -> Mark? {
        guard mark.kind == .text else { return mark }
        let finding = asks.answer(of: mark.id).flatMap(asks.ask)?.findings.first { $0.contains(mark.id) } ?? []
        return answers.first { $0.kind != .text && finding.contains($0.id) }
    }

    /// How far past its stroke's edge a click still picks an answer's mark, and past any mark the pointer
    /// still counts as on live ink.
    nonisolated static let pickReach: CGFloat = 12
    /// How far past a teardrop or an area's outline a click still opens its pin. Short, since a pin may go close
    /// beside it, but past the tip, so the second click of a double click opens the pin the first one placed.
    nonisolated static let pinReach: CGFloat = 4

    /// The index of the pin a click at `point` lands on: the topmost teardrop, or else the topmost area's outline.
    nonisolated static func pinHit(at point: CGPoint, in marks: [Mark], markStyle: MarkStyle) -> Int? {
        let onTeardrop = marks.lastIndex { mark in
            guard let pin = mark.livePin else { return false }
            return pin.square(markStyle.pin).insetBy(dx: -pinReach, dy: -pinReach).contains(point)
        }
        return onTeardrop ?? marks.lastIndex { mark in
            guard mark.livePin?.area != nil, let distance = EditorGeometry.strokeDistance(from: point, to: mark, pointScale: 1) else { return false }
            return distance <= markStyle.strokeWidth / 2 + pinReach
        }
    }

    /// The index of the mark a click at `point` picks: the topmost label it is on, or whose stroke it is
    /// near, or else the smallest loop or box it is inside, since that is where a hand goes to take what is
    /// circled. `noteBox` gives what a label draws.
    nonisolated static func answerHit(at point: CGPoint, in marks: [Mark], markStyle: MarkStyle,
                                      noteBox: (Mark) -> CGRect? = { _ in nil }) -> Int? {
        let near = marks.lastIndex { mark in
            if let box = noteBox(mark) { return box.contains(point) }
            guard let distance = EditorGeometry.strokeDistance(from: point, to: mark, pointScale: 1) else { return false }
            return distance <= markStyle.strokeWidth / 2 + pickReach
        }
        if let near { return near }
        let around = marks.indices.compactMap { index -> (index: Int, area: CGFloat)? in
            switch marks[index].geometry {
            case .ellipse(let frame) where EditorGeometry.ellipse(frame, contains: point): (index, frame.width * frame.height)
            case .rectangle(let frame) where frame.contains(point): (index, frame.width * frame.height)
            default: nil
            }
        }
        return around.min { $0.area < $1.area }?.index
    }
}
