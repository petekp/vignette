import Foundation

/// What the decision rail beside the editor's picture shows and what its keys do, for one card's
/// decision: the options staged, the answer a send from the card already gave, and what Send and
/// Return do with them (ADR 0039, ADR 0041). An answered question shows only its answer until the
/// person asks to change it. The rail shows the decision's first question; linked questions come with
/// the rail's next step.
struct DecisionRail: Equatable {
    let card: DecisionCard
    /// The sends from this card that picked an option of this question and reached the session, oldest
    /// first. Read from the request records, so a send taken back with Don't send is not among them.
    let sent: [Sent]
    /// The options' labels. When every title starts with a label of its own, "A. Lit from outside" or
    /// "2) Pill", the agent's labels lead and leave the titles; otherwise each is numbered from 1.
    let labels: [Label]
    /// The staged options' ids, in the order the card lists them.
    private(set) var staged: [String] = []
    /// The person asked to change their answer, so every option shows again.
    private(set) var isChanging = false

    struct Sent: Equatable {
        let options: [String]
        let at: Date
        /// The person's own words that went with it.
        var words: String? = nil

        /// "13 min ago".
        func age(now: Date) -> String { SentMessage.age(since: at, now: now) }
    }

    /// A staged option's title names Send only up to this many characters; past it Send says "Send".
    static let namedSendLimit = 20

    /// `sent` is every pick sent from the card's file. One sent before this question was asked answered
    /// an earlier question on the same file.
    init(card: DecisionCard, sent: [Sent]) {
        self.card = card
        labels = Self.labels(of: card.decision.questions[0].options)
        let ids = Set(card.decision.questions[0].options.map(\.id))
        self.sent = sent.filter { $0.at >= card.asked && !ids.isDisjoint(with: $0.options) }
    }

    var question: Decision.Question { card.decision.questions[0] }
    var stagedOptions: [Decision.Option] { question.options.filter { staged.contains($0.id) } }
    var stagesDestructive: Bool { newPick.contains(where: \.isDestructive) }
    private var picksSeveral: Bool { question.kind == .multi }

    // MARK: The answer

    /// The pick the session has: the newest send that made one.
    var answer: Sent? { sent.last }
    /// Only the answer shows, not the other options.
    var isFolded: Bool { answer != nil && !isChanging }

    func isAnswer(_ option: Decision.Option) -> Bool { answer?.options.contains(option.id) ?? false }

    /// Whether `option`'s card has the blue look: it is staged, or it is the answer and nothing takes its place.
    func isLit(_ option: Decision.Option) -> Bool {
        if staged.contains(option.id) { return true }
        guard isAnswer(option) else { return false }
        return isFolded || (picksSeveral ? isLocked(option) : staged.isEmpty)
    }

    /// The answer's options that can go again, which "Change answer" starts from when a question picks several.
    private var changeableAnswer: [String] {
        question.options.filter { isAnswer($0) && !isLocked($0) }.map(\.id)
    }

    /// The staged options that Send would carry as a pick. None while they are the answer the session has.
    var newPick: [Decision.Option] {
        answer != nil && staged == changeableAnswer ? [] : stagedOptions
    }

    /// Shows every option again.
    mutating func changeAnswer() {
        guard isFolded else { return }
        isChanging = true
        staged = picksSeveral ? changeableAnswer : []
    }

    /// Drops the staged options and folds the question to its answer.
    mutating func keepAnswer() {
        isChanging = false
        staged = []
    }

    /// Reads the card's sends again while the rail is open. What the person staged stays staged.
    mutating func refresh(_ sent: [Sent]) {
        var next = DecisionRail(card: card, sent: sent)
        guard next.sent != self.sent else { return }
        next.staged = staged.filter { id in next.question.options.contains { $0.id == id && !next.isLocked($0) } }
        next.isChanging = next.answer != nil && (isChanging || !next.newPick.isEmpty)
        if !next.isChanging, next.answer != nil { next.staged = [] }
        self = next
    }

    /// What an option's card in the rail shows: its label, the title after it, and the digit that stages
    /// it when the label is not that digit.
    struct Label: Equatable {
        let label: String
        let title: String
        let key: Int?
    }

    private static func labels(of options: [Decision.Option]) -> [Label] {
        let lead = options.map { leadingLabel(of: $0.title) }
        return options.indices.map { index in
            let digit = index + 1
            guard lead.allSatisfy({ $0 != nil }), let (label, title) = lead[index] else {
                return Label(label: "\(digit)", title: options[index].title, key: nil)
            }
            return Label(label: label, title: title, key: label == "\(digit)" ? nil : digit)
        }
    }

    /// A capital letter or a number of up to two digits, then "." or ")" and a space, before words.
    private static func leadingLabel(of title: String) -> (String, String)? {
        guard let match = title.firstMatch(of: #/^([A-Z]|[0-9]{1,2})[.)]\s+(\S.*)$/#) else { return nil }
        return (String(match.1), String(match.2))
    }

    func label(of option: Decision.Option) -> Label? {
        question.options.firstIndex { $0.id == option.id }.map { labels[$0] }
    }

    /// When the newest send from this card that picked `option` went.
    func sentAt(_ option: Decision.Option) -> Date? {
        sent.last { $0.options.contains(option.id) }?.at
    }

    /// An option that can't be undone goes once from its card (ADR 0041).
    func isLocked(_ option: Decision.Option) -> Bool {
        option.isDestructive && sentAt(option) != nil
    }

    /// Stages `id`: the one staged option, or toggled among several when the question picks
    /// several. While an answer is changed, pressing the answer or the staged option again goes back to the
    /// answer. False when the option is not the question's or is locked, and while only the answer shows.
    @discardableResult
    mutating func stage(_ id: String) -> Bool {
        guard !isFolded, let option = question.options.first(where: { $0.id == id }), !isLocked(option) else { return false }
        if picksSeveral {
            if staged.contains(id) { staged.removeAll { $0 == id } } else { staged.append(id) }
            staged = question.options.map(\.id).filter(staged.contains)
        } else {
            let goesBack = answer != nil && (isAnswer(option) || staged == [id])
            staged = goesBack ? [] : [id]
        }
        return true
    }

    /// A digit's option: 1 is the first.
    @discardableResult
    mutating func stage(number: Int) -> Bool {
        guard question.options.indices.contains(number - 1) else { return false }
        return stage(question.options[number - 1].id)
    }

    /// ↑ or ↓ in a question that picks one: the option above or below the staged one or the answer, past
    /// locked ones, from the first or the last when there is neither. False at either end, and while only
    /// the answer shows.
    @discardableResult
    mutating func move(by step: Int) -> Bool {
        guard !picksSeveral, !isFolded else { return false }
        let options = question.options
        var index = marked.flatMap { marked in options.firstIndex { $0.id == marked.id } } ?? (step > 0 ? -1 : options.count)
        repeat {
            index += step
            guard options.indices.contains(index) else { return false }
        } while isLocked(options[index])
        staged = isAnswer(options[index]) ? [] : [options[index].id]
        return true
    }

    /// In a question that picks one, the staged option, else the answer.
    var marked: Decision.Option? { stagedOptions.first ?? question.options.first(where: isAnswer) }

    // MARK: Send and Return

    /// Send's words: "Send", "Send Pill" when the one staged title fits, "Send 3 choices", and an option
    /// that can't be undone by its own title. A new pick for an answered question is "Change to Pill", or
    /// "Change to 2", the option's label, when the title does not fit. A title is named without the label
    /// the rail shows beside it.
    var sendTitle: String {
        let picked = newPick
        let title = { (option: Decision.Option) in label(of: option)?.title ?? option.title }
        if let destructive = picked.first(where: \.isDestructive) { return title(destructive) }
        guard let first = picked.first else { return "Send" }
        let verb = answer == nil ? "Send" : "Change to"
        if picked.count > 1 { return "\(verb) \(picked.count) choices" }
        let named = title(first)
        if named.count <= Self.namedSendLimit { return "\(verb) \(named)" }
        return answer == nil ? "Send" : "\(verb) \(label(of: first)?.label ?? named)"
    }

    enum ReturnPress: Equatable {
        /// Send what is staged, typed and drawn.
        case send
        /// An option that can't be undone is staged: it goes only by a click on Send, which says so.
        case clickToSend(String)
        /// Nothing new is staged, typed or drawn: the options pulse once.
        case nothing
    }

    /// What Return does, with words in the field or a drawing that has not gone yet.
    func returnPress(hasWords: Bool, hasDrawing: Bool) -> ReturnPress {
        if let destructive = newPick.first(where: \.isDestructive) { return .clickToSend(destructive.title) }
        return newPick.isEmpty && !hasWords && !hasDrawing ? .nothing : .send
    }

    /// The pick a send carries, with what it replaces when an earlier send from the card picked. Nil when
    /// the staged options are the answer the session has, so a follow-up never reads as a new answer.
    var picked: Decision.Picked? {
        guard !newPick.isEmpty else { return nil }
        var picked = Decision.Picked(newPick, of: question, in: card.decision)
        if let last = answer {
            picked.replaces = last.options
            picked.replacesSent = last.at
        }
        return picked
    }

    /// The chip naming what goes with the pick: "2 marks · 3 comments". Nil when nothing does.
    static func chip(marks: Int, comments: Int) -> String? {
        func count(_ n: Int, _ noun: String) -> String? { n == 0 ? nil : "\(n) \(noun)\(n == 1 ? "" : "s")" }
        let parts = [count(marks, "mark"), count(comments, "comment")].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

/// How the rail shares its height. The question and its options come first, and the message box grows
/// in what is left until the rail fills the room between the screen's margins; then its words scroll.
/// Options taller than that room scroll over a box of one line.
struct DecisionRailFit: Equatable {
    /// The height each part takes by itself.
    struct Parts: Equatable {
        /// The question.
        var head: CGFloat = 0
        var options: CGFloat = 0
        /// What came of the answer, and the way to change it. 0 with no answer.
        var foot: CGFloat = 0
        var words: CGFloat = 0
        /// The words under the message box, 0 with none.
        var under: CGFloat = 0

        var isMeasured: Bool { head > 0 && options > 0 && words > 0 }
    }

    let head: CGFloat
    let options: CGFloat
    let foot: CGFloat
    let under: CGFloat
    /// How much of the head, the options and the foot shows.
    let shownQuestion: CGFloat
    let questionScrolls: Bool
    /// How much of the message's words shows.
    let words: CGFloat
    /// The rail's height, and what it would be with nothing scrolled.
    let height: CGFloat
    let natural: CGFloat

    /// `fixed` is what the rail holds besides its parts. `oneLine` is the least of the words that shows,
    /// and words that scroll show in whole lines.
    init(_ parts: Parts, fixed: CGFloat, oneLine: CGFloat, room: CGFloat) {
        head = parts.head
        options = parts.options
        foot = parts.foot
        under = parts.under
        let question = head + options + foot
        let left = room - fixed - under
        shownQuestion = max(0, min(question, left - oneLine))
        questionScrolls = shownQuestion < question
        let leftForWords = left - shownQuestion
        words = max(oneLine, parts.words <= leftForWords ? parts.words : (leftForWords / oneLine).rounded(.down) * oneLine)
        height = shownQuestion + words + under + fixed
        natural = question + parts.words + under + fixed
    }

    /// How far the rail's top is under the top of the room: level with the picture's, and higher when
    /// its foot would pass the room's.
    static func top(height: CGFloat, pictureTop: CGFloat, room: CGFloat) -> CGFloat {
        max(0, min(max(0, pictureTop), room - height))
    }
}
