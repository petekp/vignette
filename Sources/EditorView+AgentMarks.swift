import AppKit

extension EditorView {
    func join(_ marks: [Mark], pins: AgentPin.Join = .empty) -> Drawing? {
        handOver(.agentMarks(marks, pins: pins))
    }

    func name(_ sender: String, of session: AgentAddress) -> Drawing? {
        handOver(.sessionNamed(sender, of: session))
    }
}
