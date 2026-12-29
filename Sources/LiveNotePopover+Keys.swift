import AppKit

extension NSEvent {
    /// Read from what the key types with ⌘ held, which on some layouts is another letter than without it.
    var isCommandW: Bool {
        guard type == .keyDown, modifierFlags.contains(.command), modifierFlags.isDisjoint(with: [.option, .control, .shift]) else { return false }
        return characters?.lowercased() == "w"
    }
}

extension LiveNotePopover {
    /// How long the words and the ↩ take to dim or come back as the note loses or takes the keys.
    static let focusFade: TimeInterval = 0.18
    /// How long a note waits for macOS's prompts to be answered before it stops waiting to take the keys back.
    static let promptWait: Duration = .seconds(600)
    /// How long a prompt's window may stay listed after the keys left its process, as it closes.
    static let promptClosing: Duration = .seconds(1)

    var hasKeys: Bool { content.window?.isKeyWindow == true }

    /// Shows whether it has the keys: the words, the ↩, and the cover of its glass, which changes with `fadeGlass`.
    func showsKeys(_ keys: Bool) {
        content.showsKeys(keys, duration: Self.focusFade * Settings.shared.motionScale)
        hanging.coversLightGlass = !keys
    }

    /// Sent without the keys, it goes over to the glass of the conversation that takes its place, which has no cover.
    func uncoverGlass() {
        guard hanging.coversLightGlass else { return }
        hanging.coversLightGlass = false
        fadeGlass()
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        let isRepeat = keyUnderWay?.isARepeat ?? false
        switch selector {
        case #selector(NSResponder.insertNewline(_:)):
            // Held down, Return would go on to the pins after this one, and send them.
            if !isRepeat { returnInMessage() }
            return true
        case #selector(NSResponder.cancelOperation(_:)):
            escapeInMessage()
            return true
        case #selector(NSResponder.moveUp(_:)):
            return search.command(.up, isRepeat: isRepeat)
        case #selector(NSResponder.moveDown(_:)):
            if !search.command(.down, isRepeat: isRepeat) { showTargets() }
            return true
        case #selector(NSResponder.insertTab(_:)):
            if !search.command(.tab, isRepeat: isRepeat) { step(backward: false) }
            return true
        case #selector(NSResponder.insertBacktab(_:)):
            step(backward: true)
            return true
        default:
            return false
        }
    }

    private func escapeInMessage() {
        // Held down, the Esc that ended a composition would go on to close the list of sessions.
        let hasDoneItsStep = escapeEndsComposing() || keyUnderWay?.isARepeat == true
        if !hasDoneItsStep, !search.command(.escape, isRepeat: false) { onEscape?() }
    }

    /// While text is being composed, Esc is the input method's, which keeps or drops the text.
    func closeAsEscapeDoes() {
        // Made from a CGEvent: after a dead key, AppKit types the accent for no other Esc.
        let press = CGEvent(keyboardEventSource: nil, virtualKey: 53, keyDown: true)
        press?.flags = []
        guard isComposing, let window = content.window, let escape = press.flatMap(NSEvent.init(cgEvent:)) else { return escapeInMessage() }
        window.sendEvent(escape)
    }

    /// The key down that the field is answering now. NSApp's current event is another while `take` hands one on.
    var keyUnderWay: NSEvent? {
        let event = NSWindow.keyHandedOn ?? NSApp.currentEvent
        return event?.type == .keyDown ? event : nil
    }

    /// Takes `key`, typed before the note had the keys, as NSApplication hands one on.
    func take(_ key: NSEvent) {
        guard let window = content.window, !waitsBehindReturn(key) else { return }
        // The list reads its keys from the app's queue while it is up.
        if menuOpen {
            NSApp.postEvent(key, atStart: false)
            return
        }
        let isRepeatedReturn = key.type == .keyDown && key.isARepeat && [36, 76].contains(key.keyCode)
        if isRepeatedReturn { return }
        window.takeKey(key)
    }

    /// The keys went to a prompt of macOS's own, which comes up over the person's app. Once the
    /// prompt has left and the keys are back with that app, the note takes them. The keys reaching
    /// any other app, or that app while the prompt stays up, is the person moving on, so it stops.
    func takeKeysAfterPrompts() {
        guard promptWaiting == nil else { return }
        let app = FocusReturn.shared.previousApp
        promptWaiting = Task { @MainActor [weak self] in
            defer { self?.promptWaiting = nil }
            let deadline = ContinuousClock.now + Self.promptWait
            var keysBack: ContinuousClock.Instant?
            while ContinuousClock.now < deadline {
                try? await Task.sleep(for: .milliseconds(250))
                guard let self, !Task.isCancelled else { return }
                let front = NSWorkspace.shared.frontmostApplication
                guard !SystemPrompts.isPromptApp(front) else { keysBack = nil; continue }
                let isPersonsApp = front == NSRunningApplication.current || (app != nil && front == app)
                guard isPersonsApp else { return }
                if !SystemPrompts.windowIDs().isEmpty {
                    let since = keysBack ?? .now
                    keysBack = since
                    if ContinuousClock.now - since < Self.promptClosing { continue }
                    return
                }
                Log.write("[live-ink] note takes back the keys after macOS's prompt")
                takeKeys()
                return
            }
        }
    }
}
