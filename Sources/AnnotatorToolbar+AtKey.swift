import AppKit

/// An `@` typed on the image and the keys typed after it, until the message field takes them. The
/// field comes with the session list, over half a second after the image opens.
struct KeysForMessage {
    /// The image they were typed on (`Model.imageNumber`).
    let image: Int
    let deadline: CFTimeInterval
    var keys: [NSEvent]
    var askedForField = false
    /// Cmd+Return came after them: the message is sent once they are in it. After an `@` alone nothing
    /// is, since the bar had not shown yet which session it would go to.
    var thenSends = false
    /// The app was active while they waited, so once it is not, the person went to another app.
    var sawAppActive = false
}

extension AnnotatorToolbar {
    static let keysForMessageWait: CFTimeInterval = 3

    /// A key typed on the image, before the editor sees it. True when it was taken: an `@` goes to the
    /// message field and lists the sessions there, and so do the keys typed until the field has the
    /// keyboard, which would pick tools on the image. `inNote`: the key may go on a note begun
    /// for a box or an arrow just drawn.
    func keyOnImage(_ event: NSEvent, inNote: Bool) -> Bool {
        if keysForMessage != nil { return holdForMessage(event) }
        let key = EditorCore.Key(keyCode: event.keyCode, characters: nil)
        if search.repeatsKeyThatClosedList(key, isRepeat: event.isARepeat) { return true }
        guard !inNote, !event.isARepeat, event.characters == "@", event.modifierFlags.isDisjoint(with: [.command, .control]),
              canNameASession else { return false }
        keysForMessage = KeysForMessage(image: model.imageNumber, deadline: CACurrentMediaTime() + Self.keysForMessageWait, keys: [event])
        // A turn later: a menu opened from inside the editor's keyDown takes no keys (`openTargetMenuFromKeys`).
        DispatchQueue.main.async { [weak self] in self?.typeKeysForMessage() }
        return true
    }

    /// A key typed while an `@` waits for the field. Esc takes the `@` back, and so does a Command key
    /// other than Cmd+Return, which then does what it does on the image.
    func holdForMessage(_ event: NSEvent) -> Bool {
        let key = EditorCore.Key(keyCode: event.keyCode, characters: nil), command = event.modifierFlags.contains(.command)
        guard keysForMessage?.image == model.imageNumber, !command || key == .returnKey else {
            keysForMessage = nil
            return false
        }
        if event.isARepeat, event.characters == "@" { return true }
        if key == .escape {
            keysForMessage = nil
            search.keyThatClosedList = key
        } else if command {
            keysForMessage?.thenSends = true
        } else if keysForMessage?.thenSends == false {
            keysForMessage?.keys.append(event)
        }
        return true
    }

    /// Whether the bar has a target to pick, or may once the session list answers.
    private var canNameASession: Bool {
        guard !model.sending, !model.decides else { return false }
        return model.offer.offersTarget || (model.offer == .copy && !model.listed)
    }

    /// Types the waiting keys once the field has the keyboard, and asks for it first. With no session
    /// chosen the bar has no field, so the target's menu opens instead.
    private func typeKeysForMessage() {
        if NSApp.isActive { keysForMessage?.sawAppActive = true }
        guard let waiting = keysForMessage else { return }
        let leftForAnotherApp = waiting.sawAppActive && !NSApp.isActive
        guard !leftForAnotherApp, waiting.image == model.imageNumber, canNameASession, CACurrentMediaTime() < waiting.deadline else {
            keysForMessage = nil
            return
        }
        if model.shown, model.offer == .choose, targetFrame != nil {
            keysForMessage = nil
            return NSMenu.openATurnLater { [weak self] in self?.showTargetMenu(fromKeys: true, typing: Array(waiting.keys.dropFirst())) }
        }
        if canSearchFromMessage {
            if !waiting.askedForField {
                keysForMessage?.askedForField = true
                let tookKeys = !panel.isKeyWindow
                typeInMessage()
                if tookKeys { model.tookKeysOnOpen = true }
            } else if let text = messageText {
                keysForMessage = nil
                text.putCaret(at: .max)
                if !AtSearch.canStart(in: text.string, at: text.selectedRange().location) {
                    text.insertText(" ", replacementRange: text.selectedRange())
                }
                waiting.keys.forEach(panel.sendEvent)
                if waiting.thenSends {
                    if atSearch?.isAlone == true { search.keepTarget() } else { sendFromMessage() }
                }
                return
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.01) { [weak self] in self?.typeKeysForMessage() }
    }
}
