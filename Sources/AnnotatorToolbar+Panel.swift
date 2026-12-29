import AppKit

/// Key only for the message field: a press on it takes the keys, and a press anywhere else in the
/// bar leaves them, and so the tool keys and shortcuts, with the editor window. SwiftUI's buttons
/// ask for the keys as a text field does, so `becomesKeyOnlyIfNeeded` cannot tell them apart.
@MainActor
final class ToolbarPanel: NSPanel, TypingWindow {
    let fieldName = "message"
    var onTypingEnded: (() -> Void)?
    func typingEnded() { onTypingEnded?() }
    /// The search's field holds only the letters after its `@`. The `@` is a word too.
    func holdsWords(in field: NSTextView) -> Bool { firstResponder is SearchText || !field.string.isEmpty }
    func takeKeysBack() { takeKeys() }
    /// The last left press was on the message field, until the panel resigns the keys: after that
    /// only a new press or `takeKeys` makes it key, never AppKit choosing the next key window.
    private var pressOnField = false
    private var wantsKeys = false
    /// Cmd+Return while the message field has the keys: Send, as in the editor.
    var onCommandReturn: (() -> Void)?
    /// Any other Command key while the message field has the keys, before the field sees it. True
    /// when it was taken (`FieldCommand`).
    var onCommandKey: ((NSEvent) -> Bool)?
    /// Tab or Shift+Tab (true) while the message field has the keys.
    var onTab: ((_ backward: Bool) -> Void)?
    /// A left press, with the text field it was on.
    var onPress: ((_ field: NSView?) -> Void)?
    /// A key down, before the field sees it. True when it was taken.
    var onKey: ((NSEvent) -> Bool)?
    /// A left press that is not on the message field, before the bar sees it. True when it opened the
    /// target's menu, which then tracks the press to its release.
    var onPressMenu: ((NSEvent) -> Bool)?
    /// Up on the message field's first line or Down on its last. True when it opened the target's menu.
    var onMenuKey: (() -> Bool)?
    /// An `@` was typed into the message field where a word would start, at this place in its words.
    var onAt: ((_ place: Int) -> Void)?
    /// A key down while no input method is composing, before anything else sees it, for the sessions
    /// an `@` lists. True when it was taken.
    var onSearchKey: ((NSEvent) -> Bool)?
    /// Esc while the panel has the keys and none of its views took it, as with no field typed in.
    var onUntakenEsc: ((NSEvent) -> Void)?

    override var canBecomeKey: Bool { pressOnField || wantsKeys || isKeyWindow }

    /// Delivers a key that `onKey` held, past `onKey`.
    func replay(_ event: NSEvent) { super.sendEvent(event) }

    /// Takes the keys for the message field without a press on it.
    func takeKeys() {
        wantsKeys = true
        makeKey()
        wantsKeys = false
    }
    override var canBecomeMain: Bool { false }

    override func resignKey() {
        super.resignKey()
        pressOnField = false
    }

    /// Where the caret goes the next time the message field becomes first responder, past the end for
    /// the end. AppKit selects all the words instead, and the first letter typed would replace them.
    var caretOnFocus: Int?

    override func makeFirstResponder(_ responder: NSResponder?) -> Bool {
        let made = super.makeFirstResponder(responder)
        // The editor's history holds the field's steps, so the text view keeps none of its own.
        (firstResponder as? NSTextView)?.allowsUndo = false
        if made, let place = caretOnFocus, let text = firstResponder as? NSTextView {
            caretOnFocus = nil
            text.putCaret(at: place)
        }
        return made
    }

    /// Undo or Redo (true) from the Edit menu while the message field has the keys.
    var onUndo: ((_ redo: Bool) -> Void)?
    /// The Edit menu's words for Undo or Redo (true), and whether it can act.
    var undoTitle: ((_ redo: Bool) -> (title: String, enabled: Bool))?

    /// An input method is composing a word in the field: its keys are the input method's.
    private var composing: Bool { (firstResponder as? NSTextView)?.hasMarkedText() == true }

    @objc func undo(_ sender: Any?) { if !composing { onUndo?(false) } }
    @objc func redo(_ sender: Any?) { if !composing { onUndo?(true) } }

    override func validateUserInterfaceItem(_ item: NSValidatedUserInterfaceItem) -> Bool {
        let undo = item.action == #selector(undo(_:)), redo = item.action == #selector(redo(_:))
        guard undo || redo else { return super.validateUserInterfaceItem(item) }
        guard !composing, let (title, enabled) = undoTitle?(redo) else { return false }
        (item as? NSMenuItem)?.title = title
        return enabled
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.type == .keyDown, EditorCore.Key(keyCode: event.keyCode, characters: nil) == .returnKey,
           event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command {
            // Held a moment too long, it would send again after the one that closed the sessions' list.
            if !event.isARepeat { onCommandReturn?() }
            return true
        }
        if event.type == .keyDown, onCommandKey?(event) == true { return true }
        return super.performKeyEquivalent(with: event)
    }

    override func keyDown(with event: NSEvent) {
        guard event.keyCode == 53, let onUntakenEsc else { return super.keyDown(with: event) }
        onUntakenEsc(event)
    }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .leftMouseDown, let content = contentView {
            // NSWindow makes itself key inside `super.sendEvent`, so the answer is ready before it asks.
            var view = content.hitTest(content.superview?.convert(event.locationInWindow, from: nil) ?? event.locationInWindow)
            while let current = view, !(current is NSTextField || current is NSText) { view = current.superview }
            pressOnField = view != nil
            onPress?(view)
            if !pressOnField, onPressMenu?(event) == true { return }
        }
        if event.type == .keyDown, !composing, onSearchKey?(event) == true { return }
        if event.type == .keyDown, onKey?(event) == true { return }
        if event.type == .keyDown, !composing, event.modifierFlags.isDisjoint(with: [.command, .control, .option]) {
            switch EditorCore.Key(keyCode: event.keyCode, characters: nil) {
            case .tab?:
                // The next control rather than the key view loop.
                onTab?(event.modifierFlags.contains(.shift))
                return
            case let arrow? where (arrow == .up || arrow == .down) && !event.modifierFlags.contains(.shift):
                // On the field's first line or its last, the target's menu, as on a pop-up button.
                // Within the text the arrows move the caret.
                if let text = firstResponder as? NSTextView, text.caretIsOnLine(first: arrow == .up), onMenuKey?() == true { return }
            default:
                break
            }
        }
        let at = composing ? nil : (firstResponder as? NSTextView)?.startOfWord(typing: event)
        super.sendEvent(event)
        if let at, (firstResponder as? NSTextView)?.typedAt(at) == true { onAt?(at) }
    }
}

/// A Command key the message field has no use for, which does what it does on the image instead.
/// The rest, such as Cmd+V, Cmd+A and Cmd+X, stay with the field.
enum FieldCommand: Equatable {
    /// Cmd+Z and Shift+Cmd+Z, unless a word is being composed: the editor's one history, which holds
    /// the field's typing in order with the marks.
    case undo
    case redo
    /// Cmd+W: the annotator closes, as through the main menu's Close.
    case close
    /// Cmd+Plus, Cmd+Minus and Cmd+0, by the editor's own rule.
    case zoom(EditorCore.ZoomRequest)
    /// Cmd+C in an empty field: the drawing, as Cmd+C copies it on the image with nothing selected.
    case copyDrawing

    /// `fieldEmpty`: `Model.fieldEmpty`, and no word is being composed in the field.
    init?(_ key: EditorCore.Key?, _ modifiers: EditorCore.Modifiers, fieldEmpty: Bool, composing: Bool = false) {
        guard modifiers.contains(.command), case .character(let character)? = key else { return nil }
        if character == "z", !composing, modifiers == .command || modifiers == [.command, .shift] {
            self = modifiers.contains(.shift) ? .redo : .undo
        } else if let zoom = EditorCore.zoomRequest(for: character) {
            self = .zoom(zoom)
        } else if character == "w", modifiers == .command {
            self = .close
        } else if character == "c", modifiers == .command, fieldEmpty {
            self = .copyDrawing
        } else {
            return nil
        }
    }
}

extension NSTextView {
    /// Puts the caret at `place`, or after the last word when `place` is past it.
    func putCaret(at place: Int) {
        setSelectedRange(NSRange(location: min(place, (string as NSString).length), length: 0))
    }
}

private extension NSTextView {
    /// Whether the caret is on the text's first line as laid out, or with `first` false its last.
    func caretIsOnLine(first: Bool) -> Bool {
        let length = (string as NSString).length
        guard length > 0, let layout = layoutManager, let container = textContainer else { return true }
        let caret = selectedRange().location
        let line = caret >= length && layout.extraLineFragmentTextContainer != nil
            ? layout.extraLineFragmentRect
            : layout.lineFragmentRect(forGlyphAt: layout.glyphIndexForCharacter(at: min(caret, length - 1)), effectiveRange: nil)
        layout.ensureLayout(for: container)
        let used = layout.usedRect(for: container)
        return first ? line.minY <= used.minY : line.maxY >= used.maxY
    }
}
