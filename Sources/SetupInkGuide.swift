import AppKit

// MARK: Pointing at the next step

/// The setup page's pointers at what to press next, in the agent's light: a ring round the next
/// Allow or Sign In button with its label, or, with every step taken, a note saying what to do now. They are laid
/// out as an answer's marks are (`LiveAnswerLayout`) and drawn by `LiveMarksLayer`.
@MainActor
final class SetupInkGuide {
    /// The next step: a permission to allow, then Codex's sign-in where it is offered
    /// (`ResponderStatus.codexSignInLeft`), or, with all taken, the page. Nothing is pointed at while
    /// the sign-in waits in the browser, since its button then cancels it.
    enum Pointing: Equatable {
        case accessibility, codexSignIn, signingIn, ready
        /// `isFirst` where no Accessibility step comes before it.
        case screenRecording(isFirst: Bool)

        init(seen: SetupConditions, codexSignIn: Bool = false, signingIn: Bool = false) {
            self = seen.needsAccessibility ? .accessibility
                : !seen.screenRecordingSetUp ? .screenRecording(isFirst: seen.accessibility.isOptional)
                : !codexSignIn ? .ready : signingIn ? .signingIn : .codexSignIn
        }

        /// The step pointed at, and the other steps' rows, which its label keeps off.
        var steps: (next: Step, others: [Step])? {
            switch self {
            case .accessibility: (.accessibility, [.screenRecording])
            case .screenRecording(isFirst: false): (.screenRecording, [.accessibility])
            case .screenRecording(isFirst: true): (.screenRecordingFirst, [])
            case .codexSignIn: (.codexSignIn, [.accessibility, .screenRecording])
            case .signingIn, .ready: nil
            }
        }
    }

    /// The names a step's row, the row's words and its button are found by, and the label written
    /// beside the button.
    struct Step {
        let row: String
        let words: String
        let button: String
        let label: String

        static let accessibility = Step(row: "accessibilityRow", words: "accessibilityWords",
                                        button: "accessibilityButton", label: "Start here")
        static let screenRecording = Step(row: "screenRecordingRow", words: "screenRecordingWords",
                                          button: "screenRecordingButton", label: "Then this")
        static let screenRecordingFirst = Step(row: screenRecording.row, words: screenRecording.words,
                                               button: screenRecording.button, label: accessibility.label)
        static let codexSignIn = Step(row: "codexSignInRow", words: "codexSignInWords",
                                      button: "codexSignInButton", label: "Then this")
    }

    let stage = SetupInkStage()
    let spots = ScreenSpots()
    static let footer = "footer"
    /// The room the page keeps under the cost line, which the note is placed in.
    static let noteRoom = "noteRoom"
    static let header = "header"
    /// The optional permission's row, which the marks keep off.
    static let extrasRow = "extrasRow"
    private static let rows = [Step.accessibility.row, Step.screenRecording.row]

    /// What the marks shown point at, and where it was then, in global top-left points, and the agent
    /// they are drawn as.
    private var pointing: Pointing?
    private var aimedAt: CGRect?
    private var agent: AgentClient?
    private var shown: [Mark] = []
    private var leaving: [Mark.ID: LiveMarksLayer.Finish] = [:]
    private var dark = Set<Mark.ID>()

    /// The room the page keeps for the guide's marks, at `ui`'s sizes, drawn as `agent`: the label's
    /// height under the rows, and the note's under the cost line with the gap an answer's marks keep.
    struct Rooms {
        let label: CGFloat
        let note: CGFloat

        @MainActor init(ui: UITweaks, agent: AgentClient) {
            let sizes = LiveAnswerLayout.Sizes(ui: ui)
            func height(_ text: String, isLabel: Bool) -> CGFloat {
                var mark = Mark(geometry: .text(Mark.Text(origin: .zero, text: text, wrap: sizes.textWidth, size: sizes.textSize)),
                                agent: true, agentName: agent.rawValue)
                mark.isLabel = isLabel
                return LiveAnswerLayout.noteBox(mark, sizes: sizes)?.height ?? 0
            }
            label = height(Step.screenRecording.label, isLabel: true)
            note = height(SetupInkGuide.noteText, isLabel: false) + LiveAnswerLayout.spacing
        }
    }

    /// The note's words once every step is taken.
    static var noteText: String { "Hold \(Settings.shared.data.liveInkChordChoice.glyphs) and click anywhere" }

    /// Points at `target` as `agent` once the page is on the screen, asked again until it is, and
    /// again when what it points at changes size, as a button does when its title changes.
    func point(at target: Pointing, as agent: AgentClient) {
        let aim = aim(of: target)
        let moved = aim.map { aim in aimedAt.map { abs($0.width - aim.width) > 2 || abs($0.height - aim.height) > 2 } ?? true } ?? false
        guard target != pointing || moved || agent != self.agent, let frame = stage.globalFrame else { return }
        let new = target == .signingIn ? [] : marks(for: target, as: agent, onStageAt: frame)
        // An empty answer for a target that has marks means the page is not laid out yet.
        guard !new.isEmpty || target == .signingIn else { return }
        pointing = target
        aimedAt = aim
        self.agent = agent
        let old = shown.filter { leaving[$0.id] == nil }
        for mark in old { leaving[mark.id] = .dismissed }
        shown = shown + new
        if stage.isDark { dark.formUnion(new.filter { $0.kind != .text }.map(\.id)) }
        draw(drawingOn: Set(new.map(\.id)))
        let sizes = LiveAnswerLayout.Sizes(ui: Settings.shared.data.ui)
        let frames = new.compactMap { $0.shapeExtent ?? LiveAnswerLayout.noteBox($0, sizes: sizes) }
            .map { r in [r.minX + frame.minX, r.minY + frame.minY, r.width, r.height].map { String(Int($0.rounded())) }.joined(separator: ",") }
        Log.write("[setup] live ink pointing at \(target) marks=\(new.count) agent=\(agent.rawValue) frames=\(frames.joined(separator: ";"))")
        guard !old.isEmpty else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + LiveMarksLayer.finishDuration(.dismissed)) { [weak self] in
            guard let self else { return }
            let gone = Set(old.map(\.id))
            self.shown.removeAll { gone.contains($0.id) }
            for id in gone { self.leaving[id] = nil }
            self.draw()
        }
    }

    func leave() {
        shown = []
        leaving = [:]
        pointing = nil
        aimedAt = nil
        agent = nil
        draw()
    }

    /// What `target`'s marks are laid out round, in global top-left points. The note's takes in
    /// Codex's row, so the note is laid out again when the row changes.
    private func aim(of target: Pointing) -> CGRect? {
        if let next = target.steps?.next { return spots.global(next.button) }
        guard target == .ready else { return nil }
        return (Self.rows + [Step.codexSignIn.row, Self.noteRoom]).compactMap(spots.global).reduce(CGRect.null) { $0.union($1) }
    }

    private func draw(drawingOn: Set<Mark.ID> = []) {
        let ui = Settings.shared.data.ui
        stage.marks.show(shown, markStyle: ui.markStyle, textStyle: ui.textStyle, drawingOn: drawingOn, pulsing: [],
                         finishing: leaving, overDark: dark)
    }

    /// The marks for `target`, drawn as `agent`, in the stage's points, with the stage at `frame` in
    /// global top-left points.
    private func marks(for target: Pointing, as agent: AgentClient, onStageAt frame: CGRect) -> [Mark] {
        let back = CGVector(dx: -frame.minX, dy: -frame.minY)
        // The stage's frame rather than the window's: the first pointing can come while the page is
        // still sliding in, or before a new window's first layout, and the marks move with the page.
        let room = frame.insetBy(dx: 12, dy: 12)
        // The labels keep off the other steps' rows, the words of their own row and Codex's row, as
        // an answer keeps off the person's notes, and cover the title and the line under the rows as
        // little as they can.
        let rows = Self.rows.compactMap(spots.global)
        let footer = [Self.footer].compactMap(spots.global)
        let header = [Self.header].compactMap(spots.global)
        let codex = [Step.codexSignIn.row].compactMap(spots.global)
        let extras = [Self.extrasRow].compactMap(spots.global)
        let steps = target.steps
        let ownRow = steps?.next.row == Step.codexSignIn.row
        let keptOff = (steps.map { ($0.others.map(\.row) + [$0.next.words]).compactMap(spots.global) } ?? []) + (ownRow ? [] : codex) + extras
        let scene = LiveAnswerLayout.Scene(room: room, ink: [], text: footer + header, notes: keptOff, screen: nil)
        let sizes = LiveAnswerLayout.Sizes(ui: Settings.shared.data.ui)
        let placed: [Mark]
        if let steps {
            guard let button = spots.global(steps.next.button) else { return [] }
            placed = LiveAnswerLayout.pointer(.circle, label: steps.next.label, at: button, scene: scene, sizes: sizes, agent: agent)
        } else {
            // In the room the page keeps under the cost line (`LiveInkSetupFooter`).
            let page = (rows + footer).reduce(CGRect.null) { $0.union($1) }
            guard !page.isNull, let noteRoom = spots.global(Self.noteRoom) else { return [] }
            var inRoom = scene
            inRoom.room = noteRoom
            placed = [LiveAnswerLayout.note(Self.noteText, near: page, scene: inRoom, obstacles: rows + footer + header + codex + extras, sizes: sizes,
                                            agent: agent)]
        }
        return placed.map { LiveWindows.translated($0, by: back) }
    }
}
