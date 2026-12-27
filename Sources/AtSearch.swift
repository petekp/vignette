import AppKit

/// An `@` typed where a word would start in a message, and the words after it, which search for a session
/// (`docs/rules/session-menu.md`). The words stay in the message until a session is picked.
struct AtSearch {
    /// The message it is in (`AtSearchHost.messageNumber`).
    let messageNumber: Int
    /// The message up to the `@`, with it, and the message after the search's words.
    private let before: String
    private let after: String
    /// What the words after the `@` find, and the row Return picks.
    var matches: SessionMenu.Matches
    /// The words when a row was highlighted while sessions were still coming. Until they change, that row is what they pick.
    private(set) var wordsWithEarlyRow: String?

    var highlightedRow: SessionMenu.Row? { matches.highlightedRow }
    /// Whether an arrow chose the highlighted row.
    var arrowChoseRow: Bool { highlightedRow.map { $0.id == matches.arrowRow?.id } ?? false }
    /// Only the `@` was typed, and no row was chosen: it asks for no other session than the target.
    var isAlone: Bool { matches.query.isEmpty && matches.highlighted == nil && !matches.highlightedClosed }
    /// The highlighted session, when the words are its whole title.
    var sessionNamedInFull: SessionMenu.Row? {
        highlightedRow.flatMap { !$0.startsSession && SessionMenu.isTitled($0, matches.query) ? $0 : nil }
    }

    /// `message` has an `@` at `place`, in UTF-16 units, as the field's text view counts.
    init?(typedAt place: Int, in message: String, messageNumber: Int, menu: SessionMenu.Menu, target: String? = nil) {
        let text = message as NSString
        guard place < text.length, text.substring(with: NSRange(location: place, length: 1)) == "@" else { return nil }
        self.messageNumber = messageNumber
        before = text.substring(to: place + 1)
        after = text.substring(from: place + 1)
        matches = SessionMenu.Matches(in: menu, stateToo: false, target: target)
    }

    /// Whether a word would start at `place`: the message's start, or after a space or a line break.
    static func canStart(in message: String, at place: Int) -> Bool {
        guard place > 0 else { return true }
        let text = message as NSString
        guard place <= text.length, let before = UnicodeScalar(text.character(at: place - 1)) else { return false }
        return CharacterSet.whitespacesAndNewlines.contains(before)
    }

    /// Whether `query` is the message's own words and no search: it starts with a space, holds a line
    /// break, or a space was typed and no session matches, nor may one still to be listed.
    static func ends(_ query: String, in menu: SessionMenu.Menu, sessionsAreComing: Bool = false) -> Bool {
        if query.first?.isWhitespace == true || query.contains(where: \.isNewline) { return true }
        return !sessionsAreComing && query.last?.isWhitespace == true && SessionMenu.Matches.groups(for: query, in: menu, stateToo: false).isEmpty
    }

    mutating func keepEarlyRow() {
        if highlightedRow != nil { wordsWithEarlyRow = matches.query }
    }

    /// Highlights the best match for the words in `message`, whatever was highlighted before.
    mutating func searchAgain(in message: String, menu: SessionMenu.Menu) {
        var again = matches
        again.search(words(in: message) ?? matches.query, in: menu)
        if again.highlighted != nil || !matches.highlightedClosed { matches = again }
    }

    /// Whether a space typed as sessions were still coming would have ended the search in `menu`. A highlighted session
    /// that closed was there when the space was typed.
    func wasEndedByASpace(in message: String, menu: SessionMenu.Menu) -> Bool {
        guard !matches.highlightedClosed, let words = words(in: message),
              let space = words.lastIndex(where: \.isWhitespace) else { return false }
        return Self.ends(String(words[...space]), in: menu)
    }

    /// Whether the selection is within the words after the `@`.
    func holds(_ selection: NSRange, in message: String) -> Bool {
        guard let range = range(in: message) else { return false }
        return selection.location > range.location && NSMaxRange(selection) <= NSMaxRange(range)
    }

    /// The words after the `@` in `message`, or nil once the `@` or the words around the search have changed.
    func words(in message: String) -> String? {
        guard let range = range(in: message) else { return nil }
        return (message as NSString).substring(with: NSRange(location: range.location + 1, length: range.length - 1))
    }

    /// Where the `@` and its words are in `message`, which a pick takes out.
    func range(in message: String) -> NSRange? {
        let text = message as NSString
        let start = (before as NSString).length, end = text.length - (after as NSString).length
        guard end >= start, text.substring(to: start) as NSString == before as NSString,
              text.substring(from: end) as NSString == after as NSString else { return nil }
        return NSRange(location: start - 1, length: end - start + 1)
    }
}

extension AtSearch {
    /// A session that a message names after the `@` by its whole title, with words of the message after it.
    struct NamedSession {
        let row: SessionMenu.Row
        /// The `@` and the title, in the message.
        let title: NSRange
        /// What a pick takes out: the `@`, the title and the space after it.
        let taken: NSRange
    }

    /// The session `message` names, or nil while the words may still become a longer title. Of the
    /// sessions with that title it is the one an arrow chose, else the highlighted one, else the one
    /// Return picks for the title alone.
    func namedSession(in message: String, menu: SessionMenu.Menu) -> NamedSession? {
        guard let words = words(in: message), let range = range(in: message),
              let title = SessionMenu.leadingTitle(of: words, in: menu) else { return nil }
        let seen = [matches.arrowRow, highlightedRow].lazy.compactMap { row in title.rows.first { $0.id == row?.id } }.first
        let rest = words[title.end...]
        let messageGoesOn = rest.contains { !$0.isWhitespace } && !title.mayGoOn
        guard messageGoesOn || rest.contains(where: \.isNewline), let row = seen ?? title.rows.first,
              let parting = rest.first else { return nil }
        let titled = (("@" + words[..<title.end]) as NSString).length
        let keepsParting = parting.isNewline && range.location > 0
        let partingLength = keepsParting ? 0 : (String(parting) as NSString).length
        return NamedSession(row: row, title: NSRange(location: range.location, length: titled),
                            taken: NSRange(location: range.location, length: titled + partingLength))
    }
}

extension NSTextView {
    /// The caret's place when `event` types an `@` there and a word would start there. By the
    /// character, since each keyboard layout has its own key for it.
    func startOfWord(typing event: NSEvent) -> Int? {
        guard event.typesAt else { return nil }
        let place = selectedRange().location
        return AtSearch.canStart(in: string, at: place) ? place : nil
    }

    /// Whether an `@` was just typed at `place`, and no input method is composing with it.
    func typedAt(_ place: Int) -> Bool {
        guard !hasMarkedText(), selectedRange() == NSRange(location: place + 1, length: 0) else { return false }
        return (string as NSString).substring(with: NSRange(location: place, length: 1)) == "@"
    }
}

extension NSEvent {
    var typesAt: Bool { type == .keyDown && modifierFlags.isDisjoint(with: [.command, .control]) && characters == "@" }
}

/// The text view's replacements and predictions, off while the words typed in it are a search: a
/// completion shown ahead of the caret would count as typed. `Model.searching` turns off its spelling
/// correction, which SwiftUI sets again after each letter.
@MainActor
struct TypingAsTyped {
    private weak var text: NSTextView?
    private let replaces: Bool
    private let predicts: NSTextInputTraitType

    init(in text: NSTextView) {
        self.text = text
        replaces = text.isAutomaticTextReplacementEnabled
        predicts = text.inlinePredictionType
        text.isAutomaticTextReplacementEnabled = false
        text.inlinePredictionType = .no
    }

    func restore() {
        text?.isAutomaticTextReplacementEnabled = replaces
        text?.inlinePredictionType = predicts
    }
}
