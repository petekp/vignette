import CoreGraphics
import Foundation

extension LiveAsks {
    /// What `[state]` says about an ask.
    struct Ask: Equatable {
        typealias ID = Int
        enum Phase: String {
            /// Its packet is being taken.
            case looking
            /// It has its packet and waits for the responder to answer the asks before it.
            case waiting
            case asking, answered, failed
        }
        /// Higher for each ask than for the one before. An answer put back after a failure keeps its
        /// own, earlier id.
        let id: ID
        var phase: Phase
        /// The person's marks it is about, which pulse while it is under way.
        var about: Set<Mark.ID>
        /// The marks of `about` that were new ink when the ask began, which stopping the ask makes new again.
        var fresh: Set<Mark.ID> = []
        /// It goes to a session as a note, not to the responder.
        var toSession = false
        /// The words asked with, which the note opens with again when Esc stops the ask.
        var words = ""
        /// It went by itself when the person stopped talking (`liveInkSendWhenQuiet`), so Esc takes its
        /// ink and words away rather than opening the note on them again.
        var sentOnRelease = false
        /// Where the pointer was, for an ask with no ink: it is about the window under that point, and
        /// so is an ask that follows its answer.
        var spot: CGPoint?
        var reason: String?
        var picture = false
        /// The reply as it streams in, and once it is whole. An ask from one of an answer's buttons
        /// starts with that answer's reply, which the next answer's words replace where it hangs.
        var say: Mark?
        /// The newest mark asked about, whose window the answer goes on.
        var leader: Mark.ID?
        /// The answer's actions, shown as buttons under its reply.
        var actions: [LiveAnswer.Action] = []
        /// The button of the answer this ask follows that the person used to ask it, until this ask
        /// is answered. `offersDismiss` reads it.
        var picked: LiveAnswerActions.Pick?
        /// Words typed in Reply's field and not sent, which the field opens with again, even after
        /// its panel was rebuilt while the reply was out of sight.
        var draft = ""
        /// For each of the answer's marks, the marks drawn for it, which an action names by index.
        var findings: [[Mark.ID]] = []

        var isUnderWay: Bool { [.looking, .waiting, .asking].contains(phase) }
    }
}
