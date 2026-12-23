import SwiftUI

// MARK: A session picked for the message

extension AnnotatorToolbar {
    /// A pick from the target's menu applies to the image the menu opened on (`Model.targetMenuImage`),
    /// and is dropped once another image opened or the bar left.
    func takeTargetMenuPicks() {
        targetMenuActions.onPick = { [weak self] destination, menuLine in
            guard let self else { return }
            let image = model.targetMenuImage
            // A turn later, once the menu's own event loop has ended: that loop never runs in the
            // default mode, and it can run a block of the main queue.
            RunLoop.main.perform(inModes: [.default]) { [weak self] in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    guard self.model.shown, self.model.imageNumber == image else { return Log.write("[send] pick dropped") }
                    self.choose(destination, menuLine: menuLine)
                }
            }
        }
    }

    /// Send goes to `destination` from here on, and the message field has the keys, with its caret at
    /// `place`, or after the words. With nil the field keeps its keys and caret as they are.
    func choose(_ destination: AgentDestination, menuLine: String?, caretAt place: Int? = .max) {
        Log.write("[send] picked \(destination.address.description) project=\(destination.detail) role=\(destination.role ?? "none")")
        if let menuLine { Log.write(menuLine) }
        // A session listed later must not take this pick's place because an earlier `@` names it.
        endSearch()
        // Before the pick changes the offer, which may offer the field the keys as on open.
        onPick?(destination)
        withAnimation(Anim.spring(0.35 * Settings.shared.motionScale)) { model.pick(destination) }
        if let place { typeInMessage(caretAt: place) }
    }
}
