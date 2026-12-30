import Foundation

/// What a card shows besides its picture, as the column reads it from the model. A card takes this
/// rather than observing the model, so its body runs again only when its own state changes: a scroll
/// step runs no card's body, and a hover runs the two cards it moves between.
struct CardState: Equatable {
    var hovered: Bool
    var pressed: Bool
    /// The card's drag image is out.
    var dragged: Bool
    /// The card's place in the selection, counting from 1, or nil when it is not selected.
    var selectionNumber: Int?
    var focused: Bool
    var isOut: Bool
    /// The card's image is in the transition layer, flying into or out of a stitch. The slot keeps
    /// its place in the column and draws nothing, so the image is never on screen twice.
    var isForming: Bool
    var offscreen: Bool
    var notice: CardNotices.Notice?
    /// The pins of the comment sent as this card, on its corner.
    var sentPins: SentPins?
    /// Another card in the corner is shown by an agent and this one is not, nor under the pointer.
    var dimmed: Bool
    var entering: Bool
    var entranceRank: Int?
    // The same on every card.
    var offersSelection: Bool
    var inSelectionMode: Bool
    var slidingOut: Bool

    /// The dim and the buttons go as the card is pressed, so a drag that follows lifts a picture of
    /// the card as it then looks: the drag image carries neither. A slot whose image is in the
    /// transition layer has no hover state.
    var showsButtons: Bool { hovered && !isOut && !isForming && !pressed && !dragged && !inSelectionMode && notice == nil }

    /// A focused card that holds sent pins keeps them where the circle would be, and its ring alone says it is focused. The
    /// newest card is focused as the stack opens, so its pins would be out of sight while their session works.
    var showsCircle: Bool { offersSelection && (hovered || inSelectionMode || focused && sentPins == nil) }

    /// The sent pins are out of the way of the hover state's buttons and of the selection circle.
    var hidesPins: Bool { hovered || offersSelection && inSelectionMode }

    @MainActor init(of card: Card, in model: StackModel) {
        hovered = model.hoveredCard == card.id
        pressed = model.pressedCard == card.id
        dragged = model.draggedCard == card.id
        let showsSelection = model.selectionEntrance?.cards.contains(card.id) ?? true
        selectionNumber = showsSelection ? model.selectionNumber(of: card.id) : nil
        focused = model.focused == card.id
        isOut = model.outCards.contains(card.id)
        isForming = model.forming.contains(card.id)
        // A swipe carries the column off as one piece, so the card does not slide on its own.
        offscreen = model.offscreen.contains(card.id) && !model.swipeExit
        notice = model.notices.notice(on: card.shot.key)
        sentPins = model.sentPins.isEmpty ? nil : model.sentPins[card.shot.key]
        dimmed = model.dimsUnshown && model.shown[card.id] == nil && model.hoveredCard != card.id
        entering = model.entering == card.id
        entranceRank = model.entranceRanks[card.id]
        offersSelection = model.offersSelection
        inSelectionMode = model.inSelectionMode && showsSelection
        slidingOut = model.slidingOut
    }
}
