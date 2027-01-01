import SwiftUI

/// The words' field for a message, on the bar and in the decision rail. Its placeholder is drawn here, in one colour on every
/// macOS: the system's is too faint to read on macOS 15, and a SwiftUI text field takes no colour for its own on macOS 27.
struct MessageTextField: View {
    let placeholder: String
    @Binding var text: String
    let font: Font
    let focused: Bool
    /// The words fade out, and what the field holds next fades in.
    var leaves = false
    /// An input method is composing a word, which `text` does not have yet.
    @State private var isComposing = false
    @Environment(\.colorScheme) private var colorScheme

    private static let edits = NotificationCenter.default.publisher(for: NSTextView.didChangeSelectionNotification)

    /// Clearly lighter than typed words. Every field for a message or a comment takes it.
    static let placeholderColor = NSColor.ink(dark: 0.6, light: 0.67)

    var body: some View {
        let showsPlaceholder = text.isEmpty && !(focused && isComposing)
        TextField("", text: $text, axis: .vertical)
            .textFieldStyle(.plain)
            .font(font)
            .accessibilityLabel(placeholder)
            .opacity(leaves ? 0 : 1)
            .animation(Anim.spring(Settings.shared.data.ui.agentTitleFade * Settings.shared.fadeScale), value: leaves)
            .overlay(alignment: .topLeading) {
                if showsPlaceholder {
                    Text(placeholder).font(font).foregroundStyle(Color(cgColor: Self.placeholderColor.resolved(dark: colorScheme == .dark)))
                        .allowsHitTesting(false).accessibilityHidden(true)
                }
            }
            .onReceive(Self.edits) { note in
                guard focused, let editor = note.object as? NSTextView, editor.window?.isKeyWindow == true else { return }
                isComposing = editor.hasMarkedText()
                // A word that is taken back is still there when the text view says so.
                DispatchQueue.main.async { isComposing = editor.hasMarkedText() }
            }
    }
}
