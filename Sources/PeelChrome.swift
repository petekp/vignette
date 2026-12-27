import SwiftUI

/// What a resting card wears that its sheet does not carry: its ring, its circle, its buttons and its
/// notice. They are built while the sheet is made, drawn over it as it takes the card's place, and fade there.
@MainActor
final class PeelChrome: ObservableObject {
    struct Worn: Identifiable {
        let card: Card
        let state: CardState
        /// From the top left of the screen, y down.
        let centre: CGPoint
        let size: CGSize
        let scale: CGFloat
        /// The pointer is on the delete button, which grows under it.
        let onTrash: Bool
        var id: UUID { card.id }

        init?(_ peeling: PeelCard) {
            guard let state = peeling.state else { return nil }
            card = peeling.card
            self.state = state
            centre = CGPoint(x: peeling.centre.x, y: peeling.centre.y)
            size = peeling.size
            scale = peeling.scale
            onTrash = peeling.onTrash
        }
    }

    /// How long they take to go. A notice takes as long as the dark behind it, which is on the sheet.
    static let fade = 0.06
    static let noticeFade = PeelSheets.dimSeconds
    @Published fileprivate var worn: [Worn] = []
    /// The cards whose controls show. The others' are built and wait.
    @Published fileprivate var shown: Set<UUID> = []

    func prepare(_ worn: [Worn]) {
        let new = worn.filter { one in !self.worn.contains { $0.id == one.id } }
        guard !new.isEmpty else { return }
        still { $0.worn += new }
    }

    func show(_ worn: [Worn]) {
        guard !worn.isEmpty else { return }
        still {
            $0.prepare(worn)
            $0.shown.formUnion(worn.map(\.id))
        }
    }

    func fadeOut(_ cards: Set<UUID>? = nil) {
        let left = cards.map { cards in worn.filter { !cards.contains($0.id) } } ?? []
        guard left.count < worn.count else { return }
        withAnimation(Anim.spring(Self.fade * Settings.shared.motionScale)) {
            worn = left
            shown.formIntersection(left.map(\.id))
        }
    }

    private func still(_ change: (PeelChrome) -> Void) {
        var still = Transaction()
        still.disablesAnimations = true
        withTransaction(still) { change(self) }
    }
}

struct PeelChromeView: View {
    @ObservedObject var chrome: PeelChrome

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
            ForEach(chrome.worn) { worn in
                over(worn) { CardChrome(state: worn.state, size: worn.size, ui: Settings.shared.motionUI, onTrash: worn.onTrash) }
                    .transition(.asymmetric(insertion: .identity, removal: .opacity))
            }
            ForEach(chrome.worn.filter { $0.state.notice != nil }) { worn in
                over(worn) { NoticeChrome(notice: worn.state.notice, corner: Settings.shared.motionUI.cardCornerRadius) }
                    .transition(.asymmetric(insertion: .identity, removal: noticeLeaves))
            }
            ForEach(chrome.worn.filter { $0.state.sentPins != nil && !$0.state.hidesPins }) { worn in
                over(worn) {
                    if let pins = worn.state.sentPins {
                        SentPinsCorner(pins: pins, markStyle: Settings.shared.data.ui.markStyle, still: Settings.shared.motionScale == 0)
                    }
                }
                .transition(.asymmetric(insertion: .identity, removal: noticeLeaves))
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }

    private var noticeLeaves: AnyTransition {
        .opacity.animation(Anim.spring(PeelChrome.noticeFade * Settings.shared.motionScale))
    }

    private func over(_ worn: PeelChrome.Worn, @ViewBuilder _ drawn: () -> some View) -> some View {
        drawn()
            .frame(width: worn.size.width, height: worn.size.height)
            .scaleEffect(worn.scale)
            .position(worn.centre)
            // Not 0, at which SwiftUI would put off building it.
            .opacity(chrome.shown.contains(worn.id) ? 1 : 0.001)
    }
}

private struct NoticeChrome: View {
    let notice: CardNotices.Notice?
    let corner: CGFloat

    var body: some View {
        switch notice {
        case .copied(let label): CopiedOverlay(corner: corner, label: label, overSheet: true)
        case .notCopied(let reason): CopiedOverlay(corner: corner, label: "Not copied", failure: reason, overSheet: true)
        case .notSaved(let reason): CopiedOverlay(corner: corner, label: "Not saved", failure: reason, overSheet: true)
        case .send(let send): SendOverlay(notice: send, corner: corner, onUnsend: {}, onOverControl: { _ in }, overSheet: true)
        case .shown, nil: if let band = AgentBand.of(notice: notice) { ShownOverlay(band: band, corner: corner) }
        }
    }
}

/// A picture of a card's controls as `CardView` draws them. They do nothing.
private struct CardChrome: View {
    let state: CardState
    let size: CGSize
    let ui: UITweaks
    let onTrash: Bool

    private var selected: Bool { state.selectionNumber != nil }
    private var showsCircle: Bool { state.offersSelection && (state.hovered || state.inSelectionMode || state.focused) }

    var body: some View {
        ZStack {
            if selected || state.focused {
                ui.ring(cornerRadius: ui.cardCornerRadius)
                    .stroke(selected ? Color.accentColor : .white.opacity(0.9), lineWidth: max(2, ui.cardBorderWidth))
            }
            if showsCircle {
                SelectionCircle(number: state.selectionNumber, size: ui.selectionCircleSize)
                    .padding(CardView.buttonPad)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            if state.showsButtons {
                if let copy = Config.action(id: "copy-annotated"), let symbol = copy.symbol {
                    RevealButton(symbol: symbol, label: copy.label, ui: ui) {}
                        .padding(CardView.buttonPad)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                }
                if let trash = Config.action(id: "trash"), let symbol = trash.symbol {
                    RoundButton(symbol: symbol, help: "", ui: ui, startsHovered: onTrash) {}
                        .padding(CardView.buttonPad)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                }
            }
        }
    }
}
