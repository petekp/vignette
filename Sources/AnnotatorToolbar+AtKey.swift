import AppKit

/// An `@` typed on the image and the keys typed after it, until the message field takes them. The
/// field comes with the session list, over half a second after the image opens.
struct KeysForMessage {
    /// The image they were typed on (`Model.imageNumber`).
    let image: Int
    let deadline: CFTimeInterval
    var keys: [NSEvent]
    var askedForField = false
}

extension AnnotatorToolbar {
    /// How long the keys wait for the session list and the field before they are dropped.
    static let keysForMessageWait: CFTimeInterval = 3

    /// A key typed on the image, before the editor sees it. True when it was taken: an `@` goes to the
    /// message field and lists the sessions there, and so do the keys typed until the field has the
    /// keyboard, which would pick tools on the image. `startsNote`: the key is the note's of a box or
    /// an arrow just drawn.
    func keyOnImage(_ event: NSEvent, startsNote: Bool) -> Bool {
        if keysForMessage != nil { return holdForMessage(event) }
        guard !startsNote, !event.isARepeat, event.characters == "@", event.modifierFlags.isDisjoint(with: [.command, .control]),
              canNameASession else { return false }
        keysForMessage = KeysForMessage(image: model.imageNumber, deadline: CACurrentMediaTime() + Self.keysForMessageWait, keys: [event])
        typeKeysForMessage()
        return true
    }

    /// A key typed while an `@` waits for the field. Esc takes the `@` back.
    func holdForMessage(_ event: NSEvent) -> Bool {
        guard keysForMessage?.image == model.imageNumber, !event.modifierFlags.contains(.command) else {
            keysForMessage = nil
            return false
        }
        if EditorCore.Key(keyCode: event.keyCode, characters: nil) == .escape {
            keysForMessage = nil
        } else {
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
        guard let waiting = keysForMessage else { return }
        guard waiting.image == model.imageNumber, canNameASession, CACurrentMediaTime() < waiting.deadline else {
            keysForMessage = nil
            return
        }
        if model.shown, model.offer == .choose, targetFrame != nil {
            keysForMessage = nil
            return openTargetMenuFromKeys()
        }
        if canSearchFromMessage {
            if !waiting.askedForField {
                keysForMessage?.askedForField = true
                typeInMessage()
            } else if let text = messageText {
                keysForMessage = nil
                text.putCaret(at: .max)
                if !AtSearch.canStart(in: text.string, at: text.selectedRange().location) {
                    text.insertText(" ", replacementRange: text.selectedRange())
                }
                return waiting.keys.forEach(panel.sendEvent)
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.01) { [weak self] in self?.typeKeysForMessage() }
    }
}
