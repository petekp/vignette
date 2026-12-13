import Foundation

extension EditorCore {
    /// Agents' marks and pins join the open drawing as one undo step, and go to the host straight
    /// away. The selection stays as it was. The pins join the drawing as it was before a gesture or
    /// the composer under way, which takes them in, so putting that edit back or making its step
    /// leaves them. An answer adds its comment to a pin the person is moving where it is now.
    mutating func join(_ marks: [Mark], pins answers: AgentPin.Join) {
        let placed = marks.compactMap { geometry.placed(Self.fresh($0)) }
        guard !placed.isEmpty || !answers.changes.isEmpty else { return }
        let joined = answers.pins
        step(named: .agentMarks, pins: answers.changes) { core in
            for mark in placed { core.add(mark) }
            core.drawing = core.drawing.taking(joined)
        }
        edit?.take(joined)
        handOver()
    }

}
