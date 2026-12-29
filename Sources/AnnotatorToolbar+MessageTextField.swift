import SwiftUI

/// The words' field for a message, on the bar and in the decision rail, with its placeholder always in
/// the system's placeholder colour. A plain SwiftUI text field on macOS 27 draws its own nearly as dark
/// as typed text until it is typed in, and ignores a styled prompt. While it is typed in, its own has
/// the right colour and hides behind a word an input method is composing, which `text` does not have yet.
struct MessageTextField: View {
    let placeholder: String
    @Binding var text: String
    let font: Font
    let focused: Bool
    /// The words fade out, and what the field holds next fades in.
    var leaves = false

    var body: some View {
        TextField(focused ? placeholder : "", text: $text, axis: .vertical)
            .textFieldStyle(.plain)
            .font(font)
            .accessibilityLabel(placeholder)
            .opacity(leaves ? 0 : 1)
            .animation(Anim.spring(Settings.shared.data.ui.agentTitleFade * Settings.shared.fadeScale), value: leaves)
            .overlay(alignment: .topLeading) {
                if text.isEmpty, !focused {
                    Text(placeholder).font(font).foregroundStyle(Color(nsColor: .placeholderTextColor))
                        .allowsHitTesting(false).accessibilityHidden(true)
                }
            }
    }
}
