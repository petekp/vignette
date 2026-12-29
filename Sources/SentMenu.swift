import AppKit

/// The picture's earlier sends, newest first, under "2 earlier" on the line above it. A row says when
/// and to whom, then the words. A pick puts them back in the message field.
@MainActor
final class SentMenu: NSObject {
    let menu = NSMenu()
    private let pick: (SentMessage) -> Void

    private static let wrap: CGFloat = 320, maxLines = 8

    init(_ sent: [SentMessage], now: Date, ui: UITweaks, pick: @escaping (SentMessage) -> Void) {
        self.pick = pick
        super.init()
        menu.autoenablesItems = false
        for (index, message) in sent.enumerated() {
            if index > 0 { menu.addItem(.separator()) }
            menu.addItem(item(message, now: now, ui: ui))
        }
    }

    private func item(_ sent: SentMessage, now: Date, ui: UITweaks) -> NSMenuItem {
        let item = NSMenuItem(title: "", action: #selector(picked(_:)), keyEquivalent: "")
        let heading = sent.heading(now: now), font = NSFont.menuFont(ofSize: 0)
        let title = NSMutableAttributedString(string: heading + "\n", attributes: [
            .font: SentLineView.headingFont(ui), .foregroundColor: NSColor.secondaryLabelColor,
        ])
        let words = sent.words.map { Self.wrapped($0, width: Self.wrap, font: font, lines: Self.maxLines) } ?? "Sent without words."
        title.append(NSAttributedString(string: words, attributes: [
            .font: font, .foregroundColor: sent.words == nil ? NSColor.secondaryLabelColor : .labelColor,
        ]))
        item.attributedTitle = title
        item.target = self
        item.isEnabled = sent.words != nil
        item.representedObject = sent
        item.setAccessibilityLabel(sent.words.map { "Put back: \($0), \(heading)" } ?? "\(heading), sent without words")
        return item
    }

    /// The menu's own event loop has ended a turn later.
    @objc private func picked(_ item: NSMenuItem) {
        guard let sent = item.representedObject as? SentMessage else { return }
        DispatchQueue.main.async { [pick] in pick(sent) }
    }

    /// `text` broken into lines `width` wide, which a menu's row does not do itself, and cut after `lines`.
    static func wrapped(_ text: String, width: CGFloat, font: NSFont, lines: Int) -> String {
        let string = NSAttributedString(string: text, attributes: [.font: font])
        let typesetter = CTTypesetterCreateWithAttributedString(string)
        var broken: [String] = [], start = 0
        while start < string.length {
            let rest = (text as NSString).substring(from: start)
            if broken.count == lines - 1 { broken.append(SessionMenu.fitted(rest, width: width, font: font)); break }
            let count = max(1, CTTypesetterSuggestLineBreak(typesetter, start, Double(width)))
            broken.append((text as NSString).substring(with: NSRange(location: start, length: count)).trimmingCharacters(in: .whitespaces))
            start += count
        }
        return broken.joined(separator: "\n")
    }
}
