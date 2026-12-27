import AppKit

/// A message's text field in which an `@` picks the session the message goes to (`FieldAtSearch`).
@MainActor
protocol AtSearchHost: AnyObject {
    /// The field's text view, or nil while it has none, as while it submits.
    var messageText: NSTextView? { get }
    /// Where the letters typed after the `@` begin in the message, while `messageText` is a field of their own that
    /// holds them alone. Nil while the message's own field holds them.
    var lettersStart: Int? { get }
    /// The field's words, without a word being composed. Setting it puts the words in the field.
    var storedMessage: String { get set }
    /// Which message the field holds. A search in one message ends once the field holds another.
    var messageNumber: Int { get }
    /// The most characters the field keeps, or nil when it keeps them all.
    var messageLimit: Int? { get }
    var canSearchFromMessage: Bool { get }
    var searchableSessions: SearchableSessions { get }
    /// More sessions may still be listed. Until they are, a space ends no search and words name no session.
    var sessionsAreComing: Bool { get }
    /// The row the message goes to now (`SessionMenu.Row.id`).
    var targetRowID: String? { get }
    /// Where the list goes, and the window it moves with.
    var listPlace: (place: SessionList.Place, window: NSWindow)? { get }
    /// The list opened or closed. Letters in a field of their own go into the message, after their `@`, as it closes.
    func searchChanged(isOpen: Bool)
    /// The field or the caret is leaving search words typed while sessions were still coming.
    func searchIsLeft()
    /// What is typed next is a new undo step.
    func messageTypingEnded()
    /// The message goes to `row` from here on, picked from `listed` when it was picked in the list. The caret goes to
    /// `place`, or stays where it is with nil.
    func choose(_ row: SessionMenu.Row, from listed: [SessionMenu.Row]?, caretAt place: Int?)
    /// The target now is the one wanted, and the caret goes to `place`.
    func keepTarget(caretAt place: Int)
    /// Return in the field.
    func returnInMessage()
}
