import SwiftUI

// MARK: A pick from the target's menu

extension AnnotatorToolbar {
    /// A pick from the target's menu applies to the image the menu opened on (`Model.targetMenuImage`),
    /// and is dropped once another image opened or the bar left.
    func takeTargetMenuPicks() {
        targetMenuActions.onPick = { [weak self] destination, menuLine in
            guard let self else { return }
            let image = model.targetMenuImage
            if atSearch != nil {
                atSearch?.picked = true
                panel.holdKeys()
            }
            // A turn later, once the menu's own event loop has ended: that loop never runs in the
            // default mode, and it can run a block of the main queue.
            RunLoop.main.perform(inModes: [.default]) { [weak self] in
                MainActor.assumeIsolated { self?.take(destination, menuLine: menuLine, image: image) }
            }
        }
    }

    private func take(_ destination: AgentDestination, menuLine: String?, image: Int?) {
        let at = atSearch
        let keys = at == nil ? [] : panel.takeHeldKeys() + queuedKeys()
        Log.write("[send] picked \(destination.address.description) project=\(destination.detail) role=\(destination.role ?? "none")")
        if let menuLine { Log.write(menuLine) }
        guard model.shown, model.imageNumber == image else {
            if at != nil { settleAtSearch() }
            return Log.write("[send] pick dropped")
        }
        // Before the pick changes the offer, which may offer the field the keys as on open.
        onPick?()
        let caret = at.flatMap { end($0, .removed) }
        withAnimation(Anim.spring(0.35 * Settings.shared.motionScale)) { model.pick(destination) }
        typeInMessage(caretAt: caret ?? .max)
        if at != nil { settleAtSearch(typing: keys) }
    }
}
