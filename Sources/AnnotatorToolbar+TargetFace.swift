import AppKit
import SwiftUI

/// The target's logo, name and chevron. One copy for each look of the control (`SessionControlFace`).
/// It fills the width it is given, which springs with the bar, and the chevron stays at its trailing edge.
struct TargetLabel: View {
    /// Nil with no session picked, which shows an `@` for a logo.
    let client: AgentClient?
    let id: String
    let title: String
    let nameWidth: CGFloat
    /// The search is in the control's place (`ToolbarView.searchFace`).
    let searching: Bool
    var look = SessionControlFace.Look.rest

    static let logoSize: CGFloat = 14
    static let gap: CGFloat = 6
    static let leading: CGFloat = 8
    static let trailing: CGFloat = 9
    static let chevronWidth: CGFloat = 10

    var body: some View {
        HStack(spacing: Self.gap) {
            ZStack(alignment: .leading) {
                if !searching {
                    ZStack(alignment: .leading) {
                        HStack(spacing: Self.gap) {
                            logo.frame(width: Self.logoSize, height: Self.logoSize)
                            Text(title).font(.system(size: 13, weight: .semibold))
                                .lineLimit(1).truncationMode(.middle)
                                .frame(width: nameWidth, alignment: .leading)
                        }
                        .id(id)
                        .transition(ToolbarView.nameSwap)
                    }
                    // It goes at once, so a search that ends right away never brings back a name still leaving.
                    .transition(.asymmetric(insertion: ToolbarView.searchEnd, removal: .identity))
                }
            }
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
            .clipped()
            Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold)).foregroundStyle(Color(nsColor: look.chevron))
                .frame(width: Self.chevronWidth)
                .animation(searching ? nil : ToolbarView.searchEndFade) { $0.opacity(searching ? 0 : 1) }
        }
        .foregroundStyle(Color(nsColor: look.name))
        .padding(.leading, Self.leading)
        .padding(.trailing, Self.trailing)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder private var logo: some View {
        if look == .lit {
            Color.clear
        } else if let client {
            AgentLogo(client: client, template: look == .shade)
        } else {
            Image(systemName: "at").resizable().aspectRatio(contentMode: .fit)
                .foregroundStyle(Color(nsColor: look.chevron)).accessibilityHidden(true)
        }
    }
}

/// The target's label in AppKit, which answers the pointer and the menu (`SessionControlFace`).
struct TargetFace: NSViewRepresentable {
    let label: TargetLabel
    let hovered: Bool

    func makeCoordinator() -> Shown { Shown(label: label) }

    func makeNSView(context: Context) -> SessionControlFace {
        let shown = context.coordinator
        return SessionControlFace { look in
            let copy = NSHostingView(rootView: shown.label(in: look))
            copy.sizingOptions = []
            return copy
        }
    }

    func updateNSView(_ face: SessionControlFace, context: Context) {
        let shown = context.coordinator
        shown.label = label
        withTransaction(context.transaction) {
            for case let copy as NSHostingView<TargetLabel> in face.copies { copy.rootView = shown.label(in: copy.rootView.look) }
        }
        face.set(hovered: hovered)
    }

    @MainActor final class Shown {
        var label: TargetLabel
        init(label: TargetLabel) { self.label = label }

        func label(in look: SessionControlFace.Look) -> TargetLabel {
            var label = label
            label.look = look
            return label
        }
    }
}

/// What parts the target from the words inside the message field's box: a hairline at its trailing
/// edge, and the keyboard's focus ring, inset in the box and short of the hairline, its corners
/// concentric with the box's, so it meets neither the box's edge nor the box's own ring.
struct TargetEdges: View {
    let focused: Bool
    static let hairlineWidth: CGFloat = 1
    private static let hairlineHeight: CGFloat = 16
    /// 5 pixels at 2x. The box's focus ring reaches 0.5 pt inside its edge.
    private static let inset: CGFloat = 2.5
    private static let ringWidth: CGFloat = 2

    var body: some View {
        HStack(spacing: 0) {
            RoundedRectangle(cornerRadius: FieldOutline.radius - Self.inset, style: .continuous)
                .strokeBorder(Color(nsColor: .keyboardFocusIndicatorColor), lineWidth: Self.ringWidth)
                .padding(Self.inset)
                .animation(Anim.spring(0.2 * Settings.shared.motionScale)) { $0.opacity(focused ? 1 : 0) }
            Color.primary.opacity(0.16).frame(width: Self.hairlineWidth, height: Self.hairlineHeight)
        }
        .allowsHitTesting(false)
    }
}

/// The target draws its own press (`SessionControlFace`).
struct TargetButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { configuration.label }
}

extension AnnotatorToolbar {
    /// The target's label, wherever SwiftUI put it in the bar.
    var targetFace: SessionControlFace? { Self.face(in: barView) }

    private static func face(in view: NSView) -> SessionControlFace? {
        if let face = view as? SessionControlFace { return face }
        return view.subviews.lazy.compactMap { face(in: $0) }.first
    }
}
