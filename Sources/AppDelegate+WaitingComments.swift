import AppKit

extension AppDelegate {
    func showWaitingCount() { statusCount.show(liveInk.waiting.pins.count, on: statusItem) }

    /// The comments out of sight, each a way back to it, before everything else in the menu: the number on the icon is
    /// about them.
    func addWaitingComments(to menu: NSMenu) {
        let comments = liveInk.waitingComments
        guard !comments.isEmpty else { return }
        menu.addItem(.sectionHeader(title: WaitingComment.heading(comments.count)))
        for comment in comments {
            let item = NSMenuItem(title: comment.title, action: #selector(goToComment), keyEquivalent: "")
            item.representedObject = comment.id
            if #available(macOS 14.4, *) { item.subtitle = comment.subtitle } else { item.toolTip = comment.subtitle }
            menu.addItem(item)
        }
        menu.addItem(.separator())
    }

    @objc private func goToComment(_ item: NSMenuItem) {
        guard let id = item.representedObject as? Mark.ID else { return }
        liveInk.goTo(id)
    }
}
