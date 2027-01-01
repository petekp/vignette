import SwiftUI

/// The words' part of the message box. They are laid out at the height they are going to, and the box uncovers them: a text
/// field shorter than its text scrolls to its caret, and the text would jump up a line and back.
struct DecisionMessageWords: View {
    struct Look: Equatable {
        var placeholder: String
        var height: CGFloat
    }

    @ObservedObject var bar: AnnotatorToolbar.Model
    @ObservedObject var state: RailPartState<Look>
    let onReturn: () -> Void
    let onMessageEnd: () -> Void
    let onClose: () -> Void
    let onType: () -> Void
    let onFocus: (Bool) -> Void
    /// The height of all the words.
    let onHeight: (CGFloat) -> Void
    /// A press beside the words.
    let onPressBeside: () -> Void
    @FocusState private var focused: Bool

    var body: some View {
        ScrollView {
            MessageTextField(placeholder: state.value.placeholder, text: $bar.message, font: .system(size: 13.5), focused: focused,
                             leaves: bar.messageLeaves)
                .focused($focused)
                .onSubmit { onReturn() }
                .onExitCommand { if bar.fieldEscCloses { onClose() } else { onMessageEnd() } }
                .onChange(of: bar.message) {
                    bar.cutMessageToLimit()
                    onType()
                }
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 10.5)
                .background(ScrollBarOverWords())
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { onHeight(max($0, DecisionRailView.oneLine)) }
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollTargetBehavior(WholeLines())
        .frame(height: state.value.height)
        .background { PressToType(onPress: onPressBeside) }
        // The rail's view outlives its card, and focus it took then would leave the bar's own field without any.
        .onChange(of: bar.messageAsks) { if bar.decides { focused = true } }
        .onChange(of: focused) { onFocus(focused) }
    }
}

/// The message box's second row: Send, or the way to a session it can go to.
struct DecisionSendRow: View {
    struct Look: Equatable {
        var face: SendTitleMotion.Face
        var button: DecisionSendButton.Look
        var enabled: Bool
        var hasSession: Bool
        var offersTarget: Bool
        var failure: String?
    }

    @ObservedObject var state: RailPartState<Look>
    let onSend: () -> Void
    let onChooseSession: () -> Void
    let onFailureRead: () -> Void
    let onPressBeside: () -> Void
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let look = state.value
        HStack(spacing: 8) {
            if !look.hasSession {
                Group {
                    if look.offersTarget {
                        Button("Choose a session", action: onChooseSession).buttonStyle(.link)
                    } else {
                        Text("No session to send to").foregroundStyle(DecisionRailView.quiet(dark: colorScheme == .dark))
                    }
                }
                .font(.system(size: 12)).fixedSize().padding(.leading, 4)
            }
            Spacer(minLength: 0)
            DecisionSendButton(face: look.face, look: look.button, action: onSend)
                .disabled(!look.enabled)
                // A press on a grey Send does nothing.
                .background { PressToType {} }
                .popover(isPresented: Binding(get: { look.failure != nil }, set: { if !$0 { onFailureRead() } }), arrowEdge: .bottom) {
                    FailureReason(text: look.failure ?? "")
                }
        }
        .padding(6)
        .frame(height: DecisionRailView.sendRowHeight)
        .background { PressToType(onPress: onPressBeside) }
    }
}

/// What goes with Send, and why Return did not send, under the message box.
struct DecisionUnderBox: View {
    struct Look: Equatable {
        var chip: String?
        var hint: String?
    }

    @ObservedObject var state: RailPartState<Look>
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let chip = state.value.chip {
                Text(chip).foregroundStyle(DecisionRailView.quiet(dark: colorScheme == .dark)).padding(.top, 8)
            }
            if let hint = state.value.hint {
                Text(hint).foregroundStyle(DecisionRailView.destructiveWords(dark: colorScheme == .dark)).padding(.top, 8)
                    .fixedSize(horizontal: false, vertical: true)
                    .transition(.opacity.animation(Anim.spring(0.2 * Settings.shared.motionScale)))
            }
        }
        .font(.system(size: 11.5))
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct PressToType: View {
    let onPress: () -> Void

    var body: some View {
        Color.clear.contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { _ in onPress() })
    }
}

/// A scroll of the message's words comes to rest on a whole line.
private struct WholeLines: ScrollTargetBehavior {
    func updateTarget(_ target: inout ScrollTarget, context: TargetContext) {
        target.rect.origin.y = (target.rect.minY / DecisionRailView.oneLine).rounded() * DecisionRailView.oneLine
    }
}

/// Draws the scroll bar of the scroll view it is in over the words. A bar beside them, as macOS shows with a
/// mouse connected, makes the field narrower, and macOS 15 then cuts off the end of each line being edited.
private struct ScrollBarOverWords: NSViewRepresentable {
    final class Finder: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            enclosingScrollView?.scrollerStyle = .overlay
        }
    }

    func makeNSView(context: Context) -> Finder { Finder() }
    func updateNSView(_ view: Finder, context: Context) { view.enclosingScrollView?.scrollerStyle = .overlay }
}
