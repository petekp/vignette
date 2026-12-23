import AppKit

/// The session menu as AppKit items: headers over rows, then one submenu per project. Both menus
/// build their items here and add only their own action and what the action needs.
extension SessionMenu {

    /// The agent's logo at a menu icon's size, or the fallback symbol. A menu draws an item's image
    /// at the image's own size.
    @MainActor
    static func logo(for client: AgentClient) -> NSImage? {
        guard let logo = Agent.logo(for: client.rawValue) else {
            return NSImage(systemSymbolName: Agent.fallbackSymbol, accessibilityDescription: client.label)
        }
        let small = logo.copy() as? NSImage ?? logo
        small.size = NSSize(width: 16, height: 16)
        return small
    }

    /// Puts `client`'s logo on `item`, where a menu draws an item's image. From macOS 27 AppKit hides
    /// an item's image unless the item asks for it.
    @MainActor
    static func showLogo(of client: AgentClient, on item: NSMenuItem) {
        item.image = logo(for: client)
        if #available(macOS 27.0, *) { item.preferredImageVisibility = .visible }
    }

    /// Puts a clear image of a logo's size on `item`. macOS 27 starts the title of an item with no
    /// image at the menu's left, yet measures it from where the others' titles start, so its words
    /// after a tab stop end short of theirs.
    @MainActor
    static func showSpace(on item: NSMenuItem) {
        item.image = NSImage(size: NSSize(width: 16, height: 16), flipped: false) { _ in true }
        if #available(macOS 27.0, *) { item.preferredImageVisibility = .visible }
    }

    /// The widest a row's title is drawn. A menu with less room on screen than a title needs measures
    /// it as two lines and draws its first, cut mid-sentence on a row a line too tall. 400 pt keeps a
    /// row with its logo and the words at its right inside a menu about 530 pt wide.
    static let titleWidth: CGFloat = 400
    /// AppKit measures an item's subtitle as two lines once it is wider than its title or than this,
    /// whichever is wider, then draws it on one line across the menu: the row keeps an empty line
    /// and its logo sits below its text. Measured on macOS 27.2: between 282 and 288 pt of 11 pt text.
    static let subtitleWidth: CGFloat = 280
    /// The font AppKit draws an item's subtitle in.
    static let subtitleFont = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)

    /// `text`, cut at its end with "…" when it is wider than `width` in `font`.
    static func fitted(_ text: String, width: CGFloat, font: NSFont) -> String {
        let fits = { (line: String) in (line as NSString).size(withAttributes: [.font: font]).width <= width }
        if fits(text) { return text }
        let cut = { (kept: Int) in String(text.prefix(kept)).trimmingCharacters(in: .whitespaces.union(["·"])) + "…" }
        var low = 0, high = text.count
        while low < high {
            let mid = (low + high + 1) / 2
            if fits(cut(mid)) { low = mid } else { high = mid - 1 }
        }
        return cut(low)
    }

    /// Sets `text` as the item's subtitle, cut to the width AppKit draws on one line. Before
    /// macOS 14.4 an item has no subtitle, and the tooltip is all there is.
    @MainActor
    static func setSubtitle(_ text: String, on item: NSMenuItem) {
        guard #available(macOS 14.4, *) else { return }
        let titleDrawn = (item.title as NSString).size(withAttributes: [.font: NSFont.menuFont(ofSize: 0)]).width
        item.subtitle = fitted(text, width: max(titleDrawn, subtitleWidth), font: subtitleFont)
    }

    /// One row as an item, on one line: the agent's logo, its title, and at its right what the
    /// session is doing. The tooltip holds the title and the session's details whole.
    @MainActor
    static func item(for row: Row, selected: Bool) -> NSMenuItem {
        let title = fitted(row.title, width: titleWidth, font: .menuFont(ofSize: 0))
        let item = switch row.activity {
        case .working: IndicatorItem(title: title, indicator: .working)
        case .lastActive(let ago): IndicatorItem(title: title, indicator: .lastActive(ago))
        case nil: NSMenuItem(title: title, action: nil, keyEquivalent: "")
        }
        showLogo(of: row.destination.client, on: item)
        item.state = selected ? .on : .off
        item.toolTip = row.tooltip
        return item
    }

    /// Adds each group to `menu`: its header, then its rows as `make` builds them.
    @MainActor
    static func add(_ groups: [Group], to menu: NSMenu, make: (Row) -> NSMenuItem) {
        for group in groups {
            menu.addItem(header(group.header))
            for row in group.rows { menu.addItem(make(row)) }
        }
    }

    /// Adds a search field as the menu's first row, then the top groups and, after a separator, one
    /// submenu per project holding all of its running sessions, with their count at its right. Typing in
    /// the field replaces everything the menu holds from here on with the sessions that match, the
    /// rows that start a session included. The returned search must stay alive while the menu is open.
    /// `fromAt` and `typed` are `SessionMenuSearch.install`'s.
    @MainActor
    static func add(_ sessions: Menu, to menu: NSMenu, highlightingFirstRow: Bool = false, fromAt: Bool = false,
                    typed: [NSEvent] = [], make: @escaping (Row) -> NSMenuItem) -> SessionMenuSearch {
        let search = SessionMenuSearch(sessions: sessions, menu: menu, make: make)
        search.install(highlightingFirstRow: highlightingFirstRow, fromAt: fromAt, typed: typed)
        return search
    }

    /// The menu's items with no query: the top groups, then the project submenus.
    @MainActor
    static func addAll(_ sessions: Menu, to menu: NSMenu, make: (Row) -> NSMenuItem) {
        add(sessions.top, to: menu, make: make)
        guard !sessions.projects.isEmpty else { return }
        menu.addItem(.separator())
        for project in sessions.projects {
            let item = IndicatorItem(title: project.header, indicator: .count(project.rows.count))
            showSpace(on: item)
            let submenu = NSMenu()
            submenu.autoenablesItems = false
            for row in project.rows { submenu.addItem(make(row)) }
            item.submenu = submenu
            menu.addItem(item)
        }
    }

    static let noMatch = "No session matches"
}

/// The search row of the session menu and what it does to the rows below it. The field lives in a
/// menu item's view, so it is part of the menu and not a window of its own.
@MainActor
final class SessionMenuSearch: NSObject, NSSearchFieldDelegate {
    private let sessions: SessionMenu.Menu
    private let menu: NSMenu
    private let make: (SessionMenu.Row) -> NSMenuItem
    private let field = QuietSearchField()
    private let indicators: SessionMenuIndicators
    /// Where the rows start: after the search row and whatever the menu held before it.
    private var start = 0
    /// Whether a query is typed, so the rows below are its matches.
    var isSearching: Bool { !query.trimmingCharacters(in: .whitespaces).isEmpty }
    /// The words in the field, as typed.
    var query: String { field.stringValue }
    /// Return picks the first row, so it is highlighted, also after each change to the query.
    private var highlightsFirstRow = false
    /// An `@` in the annotator's message field opened the menu (`AtSearch`).
    private var fromAt = false
    /// Backspace in the empty field closed the menu, and takes the `@` out of the message.
    private(set) var removesAt = false
    /// Keys typed before the field had the keyboard. Empty once they are on their way to it.
    private(set) var earlyKeys: [NSEvent] = []

    init(sessions: SessionMenu.Menu, menu: NSMenu, make: @escaping (SessionMenu.Row) -> NSMenuItem) {
        self.sessions = sessions
        self.menu = menu
        self.make = make
        indicators = SessionMenuIndicators(menu: menu)
    }

    /// `highlightingFirstRow` highlights the first row once the field has the keys, the row
    /// Return picks. `fromAt` lets Backspace in the empty field, or a space when no session matches,
    /// close the menu. `typed` are keys that go to the field before any other.
    func install(highlightingFirstRow: Bool = false, fromAt: Bool = false, typed: [NSEvent] = []) {
        highlightsFirstRow = highlightingFirstRow
        self.fromAt = fromAt
        earlyKeys = typed
        let holder = FieldHolder(frame: NSRect(x: 0, y: 0, width: 260, height: 34))
        holder.autoresizingMask = [.width]
        field.frame = NSRect(x: 10, y: 5, width: holder.frame.width - 20, height: 24)
        field.autoresizingMask = [.width]
        field.placeholderString = "Search sessions"
        field.delegate = self
        field.focusRingType = .none
        // In a menu, a search field's bezel draws an opaque text box, darker than the glass around
        // it. The holder draws the field's fill instead.
        field.isBezeled = false
        field.drawsBackground = false
        holder.addSubview(field)
        let item = NSMenuItem()
        item.view = holder
        menu.insertItem(item, at: 0)
        start = menu.numberOfItems
        SessionMenu.addAll(sessions, to: menu, make: make)
        indicators.refresh()
        holder.field = field
        if highlightingFirstRow || !typed.isEmpty { holder.hasKeys = { [weak self] in self?.start(in: $0) } }
    }

    /// The field has the keyboard. Each key goes to the front of the queue, so the last one posted
    /// arrives first: the highlight, then the early keys as they were typed, then any newer ones.
    private func start(in window: NSWindow) {
        guard window.isVisible else { return }
        for key in earlyKeys.reversed() {
            Self.press(key.characters ?? "", ignoringModifiers: key.charactersIgnoringModifiers ?? "", key.keyCode,
                       key.modifierFlags, isRepeat: key.isARepeat, in: window)
        }
        earlyKeys = []
        highlightFirstRow(in: window)
    }

    /// One Down key to the menu's own window, which its tracking takes as a person's Down from the
    /// field: it highlights the row below. AppKit has no call that highlights a menu item.
    private func highlightFirstRow(in window: NSWindow) {
        let isHighlighted = menu.highlightedItem.map(menu.items.contains) == true
        // While an input method composes, a Down is its own.
        let isComposing = (field.currentEditor() as? NSTextView)?.hasMarkedText() == true
        guard highlightsFirstRow, !isHighlighted, !isComposing, firstRow != nil else { return }
        let down = "\u{F701}"   // NSDownArrowFunctionKey
        Self.press(down, ignoringModifiers: down, 125, [.numericPad, .function], in: window)
    }

    private static func press(_ characters: String, ignoringModifiers: String, _ keyCode: UInt16, _ modifiers: NSEvent.ModifierFlags,
                              isRepeat: Bool = false, in window: NSWindow) {
        guard let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: modifiers,
                                           timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                           context: nil, characters: characters, charactersIgnoringModifiers: ignoringModifiers,
                                           isARepeat: isRepeat, keyCode: keyCode) else { return }
        NSApp.postEvent(event, atStart: true)
    }

    /// The first row that picks a session, as its place in the menu.
    private var firstRow: Int? {
        menu.items.indices.dropFirst(start).first { menu.items[$0].action != nil }
    }

    private func pickFirstMatch() {
        guard let index = firstRow else { return }
        menu.cancelTracking()
        menu.performActionForItem(at: index)
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(NSResponder.insertNewline(_:)):
            pickFirstMatch()
            return true
        case #selector(NSResponder.deleteBackward(_:)), #selector(NSResponder.deleteWordBackward(_:)),
             #selector(NSResponder.deleteToBeginningOfLine(_:)):
            guard fromAt, textView.string.isEmpty else { return false }
            removesAt = true
            menu.cancelTracking()
            return true
        default:
            return false
        }
    }

    func controlTextDidChange(_ note: Notification) {
        if fromAt, AtSearch.ends(query, in: sessions) { return menu.cancelTracking() }
        rebuild()
        indicators.refresh()
        if let window = field.window { highlightFirstRow(in: window) }
    }

    private func rebuild() {
        while menu.numberOfItems > start { menu.removeItem(at: start) }
        if SessionMenu.searchWords(in: query).isEmpty {
            SessionMenu.addAll(sessions, to: menu, make: make)
            return
        }
        let matches = SessionMenu.matching(query, in: sessions)
        if matches.isEmpty {
            let none = NSMenuItem(title: SessionMenu.noMatch, action: nil, keyEquivalent: "")
            none.isEnabled = false
            menu.addItem(none)
        } else {
            SessionMenu.add(matches, to: menu, make: make)
        }
    }
}

/// A search field without a bezel. NSSearchFieldCell draws and edits a borderless field's text from
/// the field's left edge, under the magnifier, so this cell puts it between the magnifier and the
/// clear button, centred on the field's height. In the menu's window, the field editor and its clip
/// view drew `textBackgroundColor` over that space while editing, an opaque box inside the
/// holder's fill, though the field draws no background. So their background is clear, which
/// draws nothing even when AppKit turns their background on.
private final class QuietSearchField: NSSearchField {
    override class var cellClass: AnyClass? {
        get { QuietSearchFieldCell.self }
        set {}
    }
}

private final class QuietSearchFieldCell: NSSearchFieldCell {
    override func drawingRect(forBounds rect: NSRect) -> NSRect {
        let font = font ?? .systemFont(ofSize: NSFont.systemFontSize)
        let lineHeight = ceil(NSLayoutManager().defaultLineHeight(for: font))
        let left = searchButtonRect(forBounds: rect).maxX
        let right = cancelButtonRect(forBounds: rect).minX
        return NSRect(x: left, y: rect.midY - lineHeight / 2, width: max(right - left, 0), height: lineHeight)
    }

    override func setUpFieldEditorAttributes(_ textObj: NSText) -> NSText {
        let editor = super.setUpFieldEditorAttributes(textObj)
        Self.clearBackground(of: editor)
        return editor
    }

    override func select(withFrame rect: NSRect, in controlView: NSView, editor textObj: NSText, delegate: Any?, start selStart: Int, length selLength: Int) {
        super.select(withFrame: drawingRect(forBounds: rect), in: controlView, editor: textObj, delegate: delegate, start: selStart, length: selLength)
        Self.clearBackground(of: textObj)
    }

    override func edit(withFrame rect: NSRect, in controlView: NSView, editor textObj: NSText, delegate: Any?, event: NSEvent?) {
        super.edit(withFrame: drawingRect(forBounds: rect), in: controlView, editor: textObj, delegate: delegate, event: event)
        Self.clearBackground(of: textObj)
    }

    /// The clip view exists only once AppKit has put the editor in the field, after the setup.
    private static func clearBackground(of editor: NSText) {
        editor.drawsBackground = false
        editor.backgroundColor = .clear
        guard let clip = editor.superview as? NSClipView else { return }
        clip.drawsBackground = false
        clip.backgroundColor = .clear
    }
}

/// The view of the search row. It draws the field's fill and gives its field the keyboard once the
/// menu's window exists.
private final class FieldHolder: NSView {
    weak var field: NSControl?
    /// Runs once, when the field has first taken the keyboard, with the menu's window.
    var hasKeys: ((NSWindow) -> Void)?

    override func draw(_ dirtyRect: NSRect) {
        guard let field else { return }
        let fill = field.frame
        NSColor.tertiarySystemFill.setFill()
        NSBezierPath(roundedRect: fill, xRadius: fill.height / 2, yRadius: fill.height / 2).fill()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard window != nil else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self, let field, let window = field.window, window.makeFirstResponder(field) else { return }
            let hasKeys = self.hasKeys
            self.hasKeys = nil
            hasKeys?(window)
        }
    }
}
