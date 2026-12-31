import AppKit

extension LiveNoteCards {
    /// A note card sent to a session: the window it was on, where its ink was, in global top-left
    /// points, and how the window looked round it until the turn's end no longer needs it.
    struct Note {
        var shot: Screenshot
        var destination: AgentDestination
        /// What its card calls the session, as the note's target showed it at Send.
        let title: String
        let window: CGWindowID?
        let ink: CGRect
        var before: Before?
        /// The person stopped the ask before its request was stored: the ask has settled what its comments and words do.
        var stoppedEarly = false
        /// Its request is stored. Before that its card is up, with its pins on their way, and nothing is sent.
        var isStored = false
        /// The result card made when the turn ended, which an answer that comes later is drawn on.
        var resultCard: Capture?
    }

    /// A window as it was captured: its picture, its frame in global top-left points, and its pixels
    /// per point. A result card's file is its picture.
    struct Capture {
        let image: CGImage
        let frame: CGRect
        let pointScale: CGFloat
        var file: Screenshot?
    }
}
