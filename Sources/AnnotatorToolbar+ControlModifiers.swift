import SwiftUI

// MARK: How the bar's controls rest, come and go, and show the keyboard's focus

/// A control that cannot be used now, beside a send in progress or a Reply with nothing new: it fades
/// back, on a spring rather than in one frame, and takes no clicks. Not `.disabled`, whose look
/// AppKit's controls switch in one frame.
struct Resting: ViewModifier {
    let resting: Bool
    init(while resting: Bool) { self.resting = resting }
    func body(content: Content) -> some View {
        content
            .opacity(resting ? 0.4 : 1)
            .allowsHitTesting(!resting)
            .animation(Anim.spring(0.3 * Settings.shared.motionScale), value: resting)
    }
}

/// A control drawn at `fraction` of its own width and cut at its trailing edge, so one the offer adds
/// or takes away opens or closes in the bar's row (`ToolbarView.slot`).
struct Reveal: ViewModifier, Animatable {
    var fraction: CGFloat
    var animatableData: CGFloat {
        get { fraction }
        set { fraction = newValue }
    }

    func body(content: Content) -> some View {
        PartWidth(fraction: fraction) { content }
            // Cut only while it opens or closes: the focus ring is drawn outside the control.
            .clipShape(SideCut(slack: fraction < 1 ? 0 : 20))
    }
}

/// A rectangle cut at its sides, `slack` past them. Above and below it reaches as far as the bar
/// leaves open, so the target rising with the message field's box (`FollowsFieldTop`) is not cut.
private struct SideCut: Shape {
    let slack: CGFloat
    func path(in rect: CGRect) -> Path {
        Path(rect.insetBy(dx: -slack, dy: -(AnnotatorToolbar.messageRoom + AnnotatorToolbar.padding)))
    }
}

/// Its one subview at its own size, laid out as `fraction` of its width.
struct PartWidth: Layout {
    var fraction: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let view = subviews.first else { return .zero }
        let size = view.sizeThatFits(.unspecified)
        return CGSize(width: size.width * max(fraction, 0), height: size.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: CGPoint(x: bounds.minX, y: bounds.midY), anchor: .leading, proposal: .unspecified)
    }
}

/// The ring around the control the keyboard's focus is on, in the system's focus colour. It comes in
/// from a little larger, as AppKit's does.
struct FocusRing: ViewModifier {
    /// Where the ring sits against the control's edge.
    enum Placement {
        /// Around the control, as AppKit draws a button's ring.
        case outside
        /// Inside the control's own bounds, on its selected fill's outline. The tools sit
        /// `ToolbarView.spacing` apart, too close for a ring outside one to clear the next one's fill.
        case inside
    }

    static let width: CGFloat = 3
    let on: Bool
    var placement = Placement.outside

    func body(content: Content) -> some View {
        content
            .overlay {
                if on {
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .strokeBorder(Color(nsColor: .keyboardFocusIndicatorColor), lineWidth: Self.width)
                        .padding(placement == .outside ? -Self.width : 0)
                        .allowsHitTesting(false)
                        .transition(.scale(scale: startScale).combined(with: .opacity))
                }
            }
            .animation(Anim.spring(0.2 * Settings.shared.motionScale), value: on)
    }

    private var radius: CGFloat {
        switch placement {
        case .outside: 9.5
        case .inside: ToolbarView.toolRadius
        }
    }

    /// Inside, the ring starts no wider than the tool plus half the gap beside it, so it never
    /// reaches the next tool's fill as it comes in.
    private var startScale: CGFloat {
        switch placement {
        case .outside: 1.25
        case .inside: (ToolbarView.toolSize.width + ToolbarView.spacing) / ToolbarView.toolSize.width
        }
    }
}

/// The open pins' count on the Comment tool, or a checkmark once every pin is resolved. It sits over
/// the tool's top right corner, and a gap round it is cut out of the tool under it, the tool's fills
/// and its focus ring included, so the ring and the badge never cross. It grows in and shrinks away
/// as the first pin is numbered and the last one goes.
struct PinBadge: ViewModifier {
    /// The open pins, 0 once every pin is resolved, or nil while there are no pins.
    let open: Int?
    /// The count shown last, which the badge keeps while it shrinks away.
    @State private var shown = 0
    @Environment(\.colorScheme) private var colorScheme
    private static let gap: CGFloat = 2
    private static let offset = CGSize(width: 6, height: -5)
    /// Past the tool on every side, so the cut leaves the focus ring and the hover's scale whole.
    private static let room: CGFloat = 12

    func body(content: Content) -> some View {
        let count = open ?? shown
        let present = open != nil
        let dark = colorScheme == .dark
        return content
            .mask {
                ZStack(alignment: .topTrailing) {
                    Rectangle().padding(-Self.room)
                    face(count).hidden()
                        .background(Capsule().padding(-Self.gap))
                        .animation(spring) { $0.scaleEffect(present ? 1 : 0.01) }
                        .offset(Self.offset)
                        .blendMode(.destinationOut)
                }
                .compositingGroup()
            }
            .overlay(alignment: .topTrailing) {
                face(count)
                    .foregroundStyle(Color(white: dark ? 0.1 : 1))
                    .background(Capsule().fill(Color(white: dark ? 0.86 : 0.22)))
                    .animation(spring) { $0.scaleEffect(present ? 1 : 0.01).opacity(present ? 1 : 0) }
                    .offset(Self.offset)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            .onChange(of: open, initial: true) { if let open { shown = open } }
    }

    private var spring: Animation { Anim.spring(0.3 * Settings.shared.motionScale, bounce: 0.25) }

    private func face(_ count: Int) -> some View {
        Group {
            if count > 0 {
                Text("\(count)").contentTransition(.numericText(value: Double(count)))
            } else {
                Image(systemName: "checkmark").font(.system(size: 8, weight: .heavy))
            }
        }
        .font(.system(size: 10, weight: .bold))
        .monospacedDigit()
        .padding(.horizontal, 4)
        .frame(minWidth: 15, minHeight: 15)
        .animation(spring, value: count)
    }
}
