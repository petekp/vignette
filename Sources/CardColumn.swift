import SwiftUI

/// The column's cards, and the gaps deleted ones hold open, which draw the card until its sheet
/// covers it and nothing after. A card is built only while its slot is within `reach` of the view, or while
/// the model keeps it built (`StackModel.keptBuilt`). Every other slot is an empty frame of the
/// card's size, so each card sits where a column of built cards puts it, and the controller's
/// frames (`StackLayout.cardFrame`) hold for every card. The view is read at the scroll, lift and
/// width drawn in this frame: SwiftUI hands an `Animatable` view each frame's value while they
/// animate, so a spring that carries the column far builds the cards it passes on the way, before
/// they come into view. Each card is drawn its lift below its slot here, not in `CardView`, so a
/// card built while the lifts spring starts where the spring is.
struct CardColumn: View, Animatable {
    @ObservedObject var model: StackModel
    let layout: StackLayout
    let motion: Double
    var scroll: CGFloat
    var liftLeft: LiftParts
    var widthScale: CGFloat
    var loneness: CGFloat

    nonisolated var animatableData: AnimatablePair<AnimatablePair<CGFloat, LiftParts>, AnimatablePair<CGFloat, CGFloat>> {
        get { AnimatablePair(AnimatablePair(scroll, liftLeft), AnimatablePair(widthScale, loneness)) }
        set { (scroll, liftLeft, widthScale, loneness) = (newValue.first.first, newValue.first.second, newValue.second.first, newValue.second.second) }
    }

    var body: some View {
        let drawnNow = StackLayout(ui: layout.ui, widthScale: widthScale)
        let column = model.slots, sizes = model.slotSizes(in: drawnNow)
        model.drawnLiftLeft = liftLeft
        model.columnDrawn(liftLeft != .zero)
        let lifts = liftLeft == .zero || model.lift.isEmpty ? [] : column.map { model.lift[$0.id].map(liftLeft.drawn) ?? 0 }
        // From where the card is drawn, so its size changes on the spring that moves it.
        let spans = loneness == 0 ? [] : drawnNow.cardSpans(sizes)
        let scales = spans.enumerated().map { index, span in
            drawnNow.scaleBehind(rise: span.bottom - (index < lifts.count ? lifts[index] : 0), loneness: loneness)
        }
        let viewTop = scroll + model.viewport
        let reach = model.viewport * StackLayout.reach
        let slots = drawnNow.slots(meeting: (scroll - reach)...(viewTop + reach), visible: scroll...viewTop,
                                   sizes: sizes, lifts: lifts)
        let kept = model.keptBuilt
        model.lowestDrawn = slots.lowest ?? 0
        return VStack(alignment: .trailing, spacing: layout.spacing) {
            ForEach(model.columnSlots, id: \.id) { index, _ in
                let slot = column[index], card = slot.card, gap = slot.gap.map { model.gaps[$0] }
                let size = widthScale == layout.widthScale ? sizes[index] : layout.drawn(card.size)
                ZStack {
                    let isWanted = gap.map { !$0.covered } ?? (slots.built.contains(index) || kept.contains(card.id))
                    if isWanted, !model.unbuilt.contains(card.id) {
                        let state = gap?.state ?? CardState(of: card, in: model)
                        CardView(card: card, state: state, ui: layout.ui,
                                 widthScale: layout.widthScale, motion: motion, model: model)
                            .equatable()
                            .allowsHitTesting(gap == nil)
                            .opacity(model.faded.contains(card.id) ? 0 : 1)
                            .modifier(BehindScale(scale: index < scales.count ? scales[index] : 1, raised: state.isRaised ? 1 : 0))
                            .animation(Anim.spring(layout.ui.hoverRevealDuration), value: state.isRaised)
                            .offset(y: index < lifts.count ? lifts[index] : 0)
                            // Built or let go out of view, at once: a fade would still be running
                            // if a fling brought it in.
                            .transition(.identity)
                    }
                }
                .frame(width: size.width, height: size.height)
                .zIndex(model.hoveredCard == card.id ? 1 : 0)   // the hover scale may hang over the card below
                .transition(.move(edge: .trailing).combined(with: .opacity))
            }
        }
        .coordinateSpace(name: "stack")
    }
}

/// A thumbnail behind the front one, drawn smaller until it is raised. Only the raise animates here: `scale` is
/// already the column's for this frame.
private struct BehindScale: ViewModifier, Animatable {
    let scale: CGFloat
    var raised: CGFloat

    nonisolated var animatableData: CGFloat {
        get { raised }
        set { raised = newValue }
    }

    func body(content: Content) -> some View { content.scaleEffect(scale + (1 - scale) * raised) }
}
