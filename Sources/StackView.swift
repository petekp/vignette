import SwiftUI

@MainActor
struct StackView: View {
    static func staggerStep(count: Int) -> Double {
        let ui = Settings.shared.motionUI
        return min(ui.staggerDelay, ui.staggerTotalMax / Double(max(1, count - 1)))
    }

    @ObservedObject var model: StackModel
    @ObservedObject private var settings = Settings.shared

    private var layout: StackLayout { StackLayout.current.at(widthScale: model.widthScale) }

    var body: some View {
        let layout = self.layout
        return ZStack(alignment: .bottomTrailing) {
            // Fully transparent pixels let events fall through to the window below, so the stack
            // would only scroll over a card; a hair of alpha makes the column catch them, out to
            // `catchReach` on its left. The clear layer fills the panel, which is wider than the
            // column while the strip is out, so the column stays against its right edge; the
            // strip's side catches nothing.
            Color.clear
            // Lone thumbnails catch nothing between the cards, except while a swipe has moved
            // them: the fingers' next events must still reach the panel where the cards were.
            Color.black.opacity(model.isStack || model.swipe != 0 ? 0.01 : 0)
                .frame(width: layout.columnWidth + layout.inset + layout.catchReach(annotating: model.annotating))
                // The panel runs down to the screen's edge; the Dock's room at the bottom of it
                // stays clear, so a click on a Dock icon under the column still reaches the Dock.
                .padding(.bottom, model.safeBottom)
                .padding(.top, StackLayout.pinRoom)
            // The swipe moves the column with the fingers, outside every animation.
            column.offset(x: model.swipe)
            if let strip = stripPlacement {
                let reveal = layout.stripReveal(rows: StackLayout.stripRows)
                SelectionStrip(cards: model.drawnSelection(), size: strip.size, reveal: reveal,
                               ui: layout.ui, motion: settings.motionScale, builtRows: model.selectionEntrance?.rows ?? .max, model: model)
                    .equatable()
                    .opacity(model.selectionEntrance == nil ? 1 : 0.001)
                    .offset(x: -(layout.inset + strip.right), y: -(layout.inset + model.safeBottom + strip.bottom))
                    .animation(Anim.spring(settings.motionUI.relayoutDuration), value: strip)
                    // Scrolling moves it with the cards, at once, and it shifts up with them for a
                    // new card; the slide-out carries it off screen.
                    .offset(x: stripSlide, y: model.scroll)
                    .modifier(DrawnLift(lift: model.selection.first.flatMap { model.lift[$0] } ?? SIMD4(repeating: 0), left: model.liftLeft))
                    .animation(Anim.spring(settings.motionUI.slideOutDuration), value: model.slidingOut)
                    .offset(x: model.swipe)
                    .transition(.opacity)
            }
        }
        .animation(layoutAnimation(0.2), value: model.columnSlots.map(\.id))
        .animation(layoutAnimation(0.15), value: model.inSelectionMode)
        .animation(layoutAnimation(0.15), value: model.annotating)
    }

    /// Layout changes animate only while cards are on screen. While the whole column is offscreen,
    /// in or out, a strip leaving the column would otherwise shift the cards as they slide
    /// in. A card joining a visible column changes the layout with animations off, and the others
    /// shift up with `StackModel.lift` instead (`ThumbnailController.shiftUp`).
    private func layoutAnimation(_ duration: Double) -> Animation? {
        let anyOnScreen = model.cards.contains { !model.offscreen.contains($0.id) }
        guard anyOnScreen else { return nil }
        return Anim.spring(duration * settings.motionScale)
    }

    private var stripPlacement: StackLayout.StripPlacement? {
        // The strip stands aside while the annotator has an image: it hangs to the left of the
        // column, inside the room the frame may grow into. The selection stays; the strip is back
        // when the session ends.
        guard model.isStack, model.inSelectionMode, model.selectionEntrance?.rows != 0, !model.annotating else { return nil }
        return layout.stripPlacement(rows: Config.stripRows.count, selection: model.selectedSlots(),
                                     cards: model.slotSizes(in: layout),
                                     scroll: model.scroll, viewport: model.viewport)
    }

    /// The strip slides out on its own spring, unless the swipe carries it with the column.
    private var stripSlide: CGFloat {
        guard model.slidingOut, !model.swipeExit else { return 0 }
        return layout.stripExitDistance
    }

    /// How much of the column's top is faded, 0 to 1. The oldest card's pins hang over that edge once it is scrolled all
    /// the way in, and only a card past it needs the fade.
    private var topFade: Double {
        guard !model.sentPins.isEmpty else { return 1 }
        let content = layout.contentHeight(cards: model.slotSizes(in: layout))
        return Double(min(max((content - model.scroll - model.viewport) / layout.inset, 0), 1))
    }

    /// The cards, newest at the bottom, pulled down by `scroll`. What leaves the viewport fades
    /// out over the panel's inset instead of being cut.
    private var column: some View {
        let inset = layout.inset
        let shadowRoom = layout.cardShadowRoom
        let safeBottom = model.safeBottom
        return CardColumn(model: model, layout: layout, motion: settings.motionScale, scroll: model.scroll,
                          liftLeft: model.liftLeft, widthScale: model.widthScale)
        .offset(y: model.scroll)
        .padding(inset)
        .padding(.bottom, safeBottom)
        // Trailing, not centered: a lone card narrower than the widest must rest where the stack will put it.
        // As tall as the panel, which shrinks only once the cards have moved: a top edge that moved with
        // the column would cut the top card off on its way down.
        .frame(minHeight: 0, maxHeight: .infinity, alignment: .bottom)
        .frame(width: layout.columnWidth + inset * 2 + StackLayout.pinRoom, alignment: .trailing)
        .mask(
            VStack(spacing: 0) {
                let past = Color.black.opacity(1 - topFade)
                past.frame(height: StackLayout.pinRoom)
                LinearGradient(colors: [past, .black], startPoint: .top, endPoint: .bottom).frame(height: inset)
                Color.black
                // The newest card rests on the viewport's bottom edge and its shadow falls in the
                // inset below it, so the fade starts under that shadow: a card in the column and
                // the same card in flight have to cast the same shadow, or one of them steps when
                // it takes the other's place. A card shadow falls downwards, so the top fade never
                // reaches one and keeps the whole inset.
                LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom)
                    .frame(height: max(0, inset - shadowRoom))
                // The Dock's room draws nothing: a card scrolled down fades out at the Dock's top
                // edge instead of covering it. The whole mask is lifted by the safe area, so the
                // fade's tail reaches the same two points past that edge (the inset less the
                // margin) by which the panel hangs past the screen's edge without a Dock.
                Color.clear.frame(height: safeBottom)
            }
        )
    }
}

/// Draws what is beside a card where the card's lift is.
private struct DrawnLift: ViewModifier, Animatable {
    let lift: SIMD4<Double>
    var left: LiftParts

    nonisolated var animatableData: LiftParts {
        get { left }
        set { left = newValue }
    }

    func body(content: Content) -> some View { content.offset(y: left.drawn(lift)) }
}

struct TactileButtonStyle: ButtonStyle {
    enum Shape { case circle, rounded, capsule }
    let shape: Shape
    /// Where the hover scale grows from. A button that grows a label to the right scales from its
    /// leading edge, so the two motions pull the same way.
    var anchor: UnitPoint = .center
    /// 1 for the strip's rows, where a scale would stretch the label and move the icon out from
    /// under the cursor.
    var hoverScale: CGFloat = 1.08
    /// Room the label is padded by so that presses around the button reach it (`hitSlop` on the
    /// buttons below). The hover fill stays on the button itself.
    var hitSlop = EdgeInsets()
    /// Drawn hovered from the start, for a picture of a button the pointer is on.
    var startsHovered = false
    /// How the hover fill grows with a label that grows on its own, on a card's send notice.
    var growth = GrowsFromCentre(landed: true)
    @State private var hover: Bool?
    private var hovered: Bool { hover ?? startsHovered }
    private var motion: Double { Settings.shared.motionScale }

    func makeBody(configuration: Configuration) -> some View {
        let fill: AnyShapeStyle = hovered ? AnyShapeStyle(.white.opacity(0.18)) : AnyShapeStyle(.clear)
        let pressed = configuration.isPressed
        // The springs reach only the fill and the scales. Around the whole label they also carried
        // any change to the label made in the same update, such as a new width when a menu opened
        // by the press closes, which then moved on its own spring while the controls around it
        // moved on another.
        return configuration.label
            .foregroundStyle(.primary)
            .background {
                Group {
                    switch shape {
                    case .circle: Circle().fill(fill)
                    case .rounded: RoundedRectangle(cornerRadius: 8, style: .continuous).fill(fill)
                    case .capsule: Capsule().fill(fill)
                    }
                }
                .padding(hitSlop)
                .animation(Anim.spring(0.12 * motion), value: hovered)
                .modifier(growth)
            }
            .animation(Anim.spring(0.12 * motion)) { $0.scaleEffect(hovered && !pressed ? hoverScale : 1, anchor: anchor) }
            .animation(Anim.spring(0.2 * motion, bounce: 0.3)) { $0.scaleEffect(pressed ? 0.9 : 1, anchor: anchor) }
            .onHover { hover = $0 }
    }
}

/// Flush over a card after a copy: the veil fades in, the mark springs in, and both fade out. A
/// copy that failed shows its reason under the label, as a failed send does.
struct CopiedOverlay: View {
    let corner: CGFloat
    let label: String
    var failure: String? = nil
    /// Drawn as it stands once landed, without its veil, over a deleted card's sheet (`PeelChrome`).
    var overSheet = false
    @State private var hasLanded = false
    private var landed: Bool { hasLanded || overSheet }

    var body: some View {
        ZStack {
            if !overSheet { RoundedRectangle(cornerRadius: corner, style: .continuous).fill(.black.opacity(CardNotices.veil)) }
            VStack(spacing: 2) {
                if failure == nil {
                    CheckCoin(diameter: 22, spins: !overSheet)
                } else {
                    Image(systemName: "exclamationmark.circle.fill").font(.system(size: 22, weight: .bold)).foregroundStyle(.red)
                }
                Text(label).font(.system(size: 12, weight: .semibold)).foregroundStyle(.white)
                if let failure {
                    Text(failure).font(.system(size: 11, weight: .medium)).foregroundStyle(.white.opacity(0.85))
                        .multilineTextAlignment(.center).lineLimit(3)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 8).padding(.top, 1)
                }
            }
            .scaleEffect(landed ? 1 : 0.3)
            .opacity(landed ? 1 : 0)
        }
        .onAppear { withAnimation(Anim.spring(0.4 * Settings.shared.motionScale, bounce: 0.45)) { hasLanded = true } }
        .allowsHitTesting(false)
    }
}

/// A label beside an icon, out while `revealed`, with its shortcut after it. The width and the
/// opacity are animated from that one bool by whatever animation the caller puts around it; the
/// label is never inserted or removed, because a removal transition starts again from nothing and
/// jumps when the cursor leaves halfway. `box` is the part of `width`
/// the text sits in, the same for every row, so the shortcuts line up in a column.
struct RevealedLabel: View {
    let text: String
    var shortcut: String = ""
    let size: CGFloat
    let width: CGFloat
    var box: CGFloat = 0
    let revealed: Bool

    var body: some View {
        // The same font ButtonLabel measured; the text keeps its own width and the frame around it
        // is what grows, so the label is uncovered from the icon outwards.
        HStack(spacing: 0) {
            Text(text).font(.system(size: size, weight: .semibold))
            if !shortcut.isEmpty {
                Spacer(minLength: StackLayout.stripShortcutGap)
                Text(shortcut).font(.system(size: size, weight: .semibold)).opacity(0.55)
            }
        }
        .frame(width: shortcut.isEmpty ? nil : box, alignment: .leading)
        .fixedSize()
        .frame(width: revealed ? width : 0, alignment: .leading)
        .opacity(revealed ? 1 : 0)
        .clipped()
        .contentShape(Rectangle())   // clipping hides the text; the hit area has to shrink with it
    }
}

/// An icon button whose label comes out beside it while the cursor is on it. At rest it is the same
/// circle as the other icon buttons. It grows to the right, from a leading edge that never moves,
/// so the icon stays under the cursor and the buttons around it stay where they are.
struct RevealButton: View {
    let symbol: String
    let label: String
    let ui: UITweaks
    var hitSlop = EdgeInsets()
    let action: () -> Void
    @State private var hovered = false

    private var labelSize: CGFloat { ui.buttonIconSize - 1 }
    private var revealWidth: CGFloat { ButtonLabel.width(label, size: labelSize) + ui.buttonSpacing * 2 }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 0) {
                Image(systemName: symbol).font(.system(size: ui.buttonIconSize, weight: .semibold))
                    .frame(width: ui.buttonSize, height: ui.buttonSize)
                RevealedLabel(text: label, size: labelSize, width: revealWidth, revealed: hovered)
            }
            .foregroundStyle(.white)
            .frame(height: ui.buttonSize)
            .background(GlassShadeFill(Capsule()))
            .background(Capsule().fill(.regularMaterial))
            .overlay(Capsule().stroke(.white.opacity(0.25), lineWidth: 0.5))
            .shadow(color: .black.opacity(0.3), radius: 4, y: 2)
            // In the label, since a button acts only on presses on its label.
            .padding(hitSlop)
            .contentShape(Rectangle())
        }
        .buttonStyle(TactileButtonStyle(shape: .capsule, anchor: .leading, hitSlop: hitSlop))
        .onHover { hovered = $0 }
        .padding(hitSlop.negated)
        .animation(Anim.spring(ui.hoverRevealDuration), value: hovered)
    }
}

struct RoundButton: View {
    let symbol: String
    let help: String
    let ui: UITweaks
    var hitSlop = EdgeInsets()
    var startsHovered = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: ui.buttonIconSize, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: ui.buttonSize, height: ui.buttonSize)
                .background(GlassShadeFill(Circle()))
                .background(Circle().fill(.regularMaterial))
                .overlay(Circle().stroke(.white.opacity(0.25), lineWidth: 0.5))
                .shadow(color: .black.opacity(0.3), radius: 4, y: 2)
                .padding(hitSlop)
                .contentShape(Rectangle())
        }
        .buttonStyle(TactileButtonStyle(shape: .circle, hitSlop: hitSlop, startsHovered: startsHovered))
        .padding(hitSlop.negated)
        .help(help)
    }
}

extension EdgeInsets {
    /// Padding by these insets takes back padding by the originals, so a view can take more room for
    /// its hit area without moving anything around it.
    var negated: EdgeInsets { EdgeInsets(top: -top, leading: -leading, bottom: -bottom, trailing: -trailing) }
}
