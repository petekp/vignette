import AppKit
import Combine

/// What the editor keeps for its pins beside the core.
@MainActor
final class EditorPinUI: NSObject {
    let pins = EditorPins()
    var composer: PinPopover?
    var hoverCard: PinHoverCard?
    /// The cards on screen: the one growing or grown, and any still going back into their teardrops.
    let cards = NSHashTable<PinHoverCard>.weakObjects()
    /// The cards drawing their pin's teardrop, which the editor leaves out meanwhile.
    var coveringCards: [ObjectIdentifier: Pin.ID] = [:]

    override init() {
        super.init()
        pins.edgesStepped = { [weak self] in self?.tintCards() }
    }

    /// Gives each card on screen its pin's edge as it shows, so a card fades with the teardrop it covers.
    private func tintCards() {
        for card in cards.allObjects {
            if let teardrop = pins.teardrop(of: card.pin) { card.wear(teardrop.tint) }
        }
    }
    /// The pin the pointer rests on before its card grows, the timer that ends the wait, and whether it has.
    var cardWait: (pin: Pin.ID, timer: Timer, rested: Bool)? {
        didSet { if oldValue?.timer !== cardWait?.timer { oldValue?.timer.invalidate() } }
    }
    var showingPins = false, showPinsAgain = false
    /// The pin a press landed on, which grows no card until the pointer has left it.
    var pressedPin: Pin.ID?
    /// A press on a card's panel, held to its release: the card, where the press began on screen, and the
    /// centre of the card's teardrop on screen when it began on the card.
    var cardPress: (card: PinHoverCard, origin: CGPoint, pin: CGPoint?)?
    /// Where the last press on a card was, in the window, so the second press of a double-click there
    /// does not land on what was under the card.
    var cardClick: CGRect?
    /// A drag runs with the popover open: a resize of its pin's area, which took the keys from its field.
    var resizingOpenPin = false
    /// What the pins showed as the editor parked. They keep their outlines and their places in front until its window is hidden.
    var atPark: EditorPins.Shown?
    /// The menu of pins a cluster or the Comment tool opened, from its asking until it closes.
    var list: NSMenu?
    let listActions = PinListActions()
    var elements: [Pin.ID: PinElement] = [:]
    /// The order VoiceOver's Pins rotor goes through, by number.
    var rotorOrder: [Pin.ID] = []
    /// Called when the count changes: the Comment tool's badge shows it.
    var onCount: ((PinCount) -> Void)?
    var count = PinCount()
    /// Show this rect of a pin, in image px, panning a magnified picture just far enough.
    var onReveal: ((CGRect) -> Void)?
    /// A pin is being opened whose place is already on its way into view.
    var isMovingToPin = false
    /// The screen beside the stack's column, which the hover card keeps to, or nil with no column beside
    /// the editor.
    var roomBesideStack: (() -> NSRect?)?
    /// What the open pin's popover never lies over, on the screen, each as it is drawn now: the stack's
    /// column or a lone thumbnail, a decision's panel, and the toolbar.
    var neighbours: (() -> [NSRect])?
    /// Tells the editor of each change of the stack (`stackChanged`).
    var stackChanges: AnyCancellable?
    /// What the open pin's popover says about its comments reaching a session.
    var live: ((Pin) -> PinLiveComments)?
    /// The tooltip over the comment offer's teardrop, and the rect in the view it covers.
    var offerToolTip: (rect: CGRect, tag: NSView.ToolTipTag)?
    weak var view: EditorView?
}

extension EditorView {
    /// A zoom step: the core hears the part of the picture in view and the pointer's place over it, as
    /// the picture moves under a pointer that stays still, then the zoom, which redraws.
    func zoomChanged() {
        message(.viewChanged(visible: resolution.visible))
        if let pointer = pointerOverMovedPicture() { message(pointer) }
        handle(.zoomChanged(zoom))
    }

    func showPins() {
        // A card that starts or stops drawing its pin's teardrop asks for the pins again, from inside this.
        guard !pinUI.showingPins else { pinUI.showPinsAgain = true; return }
        pinUI.showingPins = true
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer {
            CATransaction.commit()
            pinUI.showingPins = false
            if pinUI.showPinsAgain {
                pinUI.showPinsAgain = false
                showPins()
            }
        }
        pinUI.atPark = core.isOpen ? nil : pinUI.atPark ?? pinUI.pins.shown
        let atPark = pinUI.atPark
        // A parked core no longer hears the zoom, which springs back to fit before the window is hidden.
        let placement = atPark.map { core.pinPlacement(apart: $0.placement.front, side: core.markStyle.pin.side / zoom) } ?? core.pinPlacement
        let carded = hoverCardPin(placement)
        let cardedPins: Set<Pin.ID> = carded.map { [$0] } ?? []
        if core.isOpen, case .pin? = core.hover { pinUI.pins.warmth.isOnPin = true } else { pinUI.pins.warmth.isOnPin = carded != nil }
        // The card's panel takes the pointer from the editor, so the core no longer sees its pin hovered.
        let outlined = core.outlinedPins.union(cardedPins).union(atPark?.outlined.map(\.id) ?? [])
        // A card covers its teardrop until it has shrunk back into it, after the pointer left, so the teardrop's
        // selection ring would show at the card's corner.
        let covered = Set(pinUI.coveringCards.values)
        let ringed = core.selection.subtracting(cardedPins).subtracting(covered)
        pinUI.pins.show(EditorPins.Shown(placement: placement, outlined: core.drawing.pins.filter { outlined.contains($0.id) },
                                         selected: ringed, handles: core.areaPinCorners.map { [$0] } ?? [], markStyle: core.markStyle,
                                         transform: toView, covered: covered, offer: core.commentOffer ?? atPark?.offer, raised: outlined, held: core.heldPins),
                        over: marksUnderPins)
        showOfferToolTip(core.commentOffer)
        followOpenPin(placement)
        let resizing = core.composer != nil && core.gesture != nil
        if pinUI.resizingOpenPin, !resizing { pinUI.composer?.takeKeys() }
        pinUI.resizingOpenPin = resizing
        showPinElements(placement)
        showHoverCard(carded)
        let numbered = core.drawing.pins.filter { $0.number > 0 }
        let count = PinCount(all: numbered.count, open: numbered.filter { !$0.isResolved }.count)
        if count != pinUI.count {
            pinUI.count = count
            pinUI.onCount?(count)
        }
    }

    /// Gives the pins the screenshot, which their edges follow and their glass bends.
    func showBehindPins(_ image: CGImage?, of drawing: Drawing) {
        picture.marks.glass = pinUI.pins
        pinUI.pins.backdrop = Thumbnailer.luminance(under: drawing, in: image)
        pinUI.pins.behind.show(image, pixels: drawing.pixels.bounds.size)
    }

    /// Gives the pins a larger decode of the screenshot they have.
    func showBehindPins(sharper image: CGImage) {
        pinUI.pins.backdrop = Thumbnailer.luminance(under: core.drawing, in: image)
        pinUI.pins.behind.show(image, pixels: core.drawing.pixels.bounds.size, sharper: true)
    }

    /// The marks but the pins, without a text being typed, which its field shows.
    private var marksUnderPins: PinBackdrop.Marks {
        let drawing = core.drawing, geometry = core.geometry, typing = core.typing?.id
        return PinBackdrop.Marks(marks: drawing.marks.filter { $0.id != typing }, pixels: drawing.pixels, pointScale: drawing.pointScale,
                                 style: core.style, markStyle: core.markStyle, extent: geometry.extent(of:))
    }

    /// `EditorPinUI.roomBesideStack` in the view.
    var roomBesideStack: CGRect? {
        guard let window, let room = pinUI.roomBesideStack?() else { return nil }
        return convert(window.convertFromScreen(room), from: nil)
    }

    func toolbarPressed() { handle(.toolbarPressed) }

    /// "Make it a comment" over the whole teardrop the offer grows to, so the tooltip stays put as it grows.
    /// The view gives the words (`view(_:stringForToolTip:point:userData:)`), since AppKit keeps the owner
    /// of a tooltip rect without retaining it.
    private func showOfferToolTip(_ offer: EditorCore.CommentOffer?) {
        let rect = offer.map { $0.whole.applying(toView) }
        guard rect != pinUI.offerToolTip?.rect else { return }
        if let shown = pinUI.offerToolTip { removeToolTip(shown.tag) }
        pinUI.offerToolTip = rect.map { ($0, addToolTip($0, owner: self, userData: nil)) }
    }

    static let makeCommentLabel = "Make it a comment"

    /// Where pin `id` is in the view: its teardrop, or its cluster's capsule.
    private func anchor(of id: Pin.ID?, in placement: PinPlacement) -> CGRect? {
        guard let id else { return nil }
        if let drop = placement.drops.first(where: { $0.id == id }) { return drop.square.applying(toView) }
        return placement.clusters.first { $0.pins.contains(id) }?.frame.applying(toView)
    }

    // MARK: A cluster's list and the toolbar's

    func showCluster(_ ids: [Pin.ID], at frame: CGRect) {
        showPinList(ids.compactMap(core.pin), under: frame.applying(toView), of: self)
    }

    /// Every pin with a number, in a menu under `rect` in `view`: the Comment tool's list. The open
    /// pins come first, then the resolved ones under a Resolved heading, each in number order.
    func showPinList(from rect: CGRect, of view: NSView) {
        let pins = core.drawing.pins.filter { $0.number > 0 }.sorted { $0.number < $1.number }
        showPinList(pins, under: rect, of: view)
    }

    /// Opens pin `id`, chosen in a list or by VoiceOver, first bringing its teardrop and area into view: the
    /// picture pans to show them, or zooms to fit when they are larger than what is in view.
    func openInView(_ id: Pin.ID) {
        guard let pin = core.pin(id) else { return }
        let placement = core.pinPlacement, visible = core.visible
        let teardrop = placement.drops.first { $0.id == id }?.square ?? placement.clusters.first { $0.pins.contains(id) }?.frame
        let place: CGRect
        switch pin.place {
        case .point(let point): place = CGRect(origin: point, size: .zero)
        case .area(let frame, _): place = frame
        }
        let shown = teardrop.map(place.union) ?? place
        if shown.width > visible.width || shown.height > visible.height { onZoom?(.fit) } else { pinUI.onReveal?(shown) }
        pinUI.isMovingToPin = true
        handle(.composer(.open(id)))
        pinUI.isMovingToPin = false
    }

    /// The image changed or the editor is leaving: a list open from it goes.
    func closePinList() {
        pinUI.list?.cancelTracking()
        pinUI.list = nil
    }

    /// `pins` as a menu under `rect` in `view`, a pull-down's place. It opens a turn later, as the
    /// target's menu does: opened inside the editor's keyDown, a menu took no keys. A pick is applied a
    /// turn later too, once the menu's event loop has ended.
    private func showPinList(_ pins: [Pin], under rect: CGRect, of view: NSView) {
        closePinList()
        let menu = NSMenu()
        menu.autoenablesItems = false
        let open = pins.filter { !$0.isResolved }, resolved = pins.filter(\.isResolved)
        for pin in open { menu.addItem(pinListItem(pin)) }
        if !resolved.isEmpty {
            if !open.isEmpty { menu.addItem(.separator()) }
            menu.addItem(.sectionHeader(title: "Resolved"))
            for pin in resolved { menu.addItem(pinListItem(pin)) }
        }
        pinUI.listActions.pick = { [weak self] id in DispatchQueue.main.async { self?.openInView(id) } }
        pinUI.list = menu
        NSMenu.openATurnLater { [weak self, weak view] in
            guard let self, let view, pinUI.list === menu else { return }
            menu.popUp(positioning: nil, at: NSPoint(x: rect.minX, y: view.isFlipped ? rect.maxY : rect.minY), in: view)
            if pinUI.list === menu { pinUI.list = nil }
        }
    }

    /// A pin's row: its teardrop as it looks on screen, then its first comment on one line, an agent's
    /// in the system's monospaced face, as an agent's pin number is, and a resolved pin's in the secondary
    /// label colour. The tooltip holds the comment whole.
    func pinListItem(_ pin: Pin) -> NSMenuItem {
        let ui = Settings.shared.data.ui, menuFont = NSFont.menuFont(ofSize: 0)
        let agent = pin.color == .agent
        let font = agent ? NSFont.monospacedSystemFont(ofSize: menuFont.pointSize, weight: .regular) : menuFont
        let first = pin.comments.first?.text.asOneLine ?? ""
        let item = NSMenuItem(title: "", action: #selector(PinListActions.picked(_:)), keyEquivalent: "")
        item.attributedTitle = NSAttributedString(string: SessionMenu.fitted(first, width: ui.pinListTitleWidth, font: font), attributes: [
            .font: font, .foregroundColor: pin.isResolved ? NSColor.secondaryLabelColor : NSColor.labelColor,
        ])
        item.target = pinUI.listActions
        item.representedObject = pin.id
        item.toolTip = pin.comments.first?.text
        item.setAccessibilityLabel("\(pin.spokenName): \(first)")
        item.image = Self.pinImage(number: pin.number, maker: pin.maker, resolved: pin.isResolved, side: ui.pinListImageSize, markStyle: core.markStyle)
        if #available(macOS 27.0, *) { item.preferredImageVisibility = .visible }
        return item
    }

    /// The teardrop of a pin `maker` made, `side` pt across, wearing `number` or its maker's face, drawn
    /// flat, grey when `resolved`, as a menu's row shows it.
    static func pinImage(number: Int, maker: PinMaker, resolved: Bool = false, side: CGFloat, markStyle: MarkStyle) -> NSImage {
        NSImage(size: NSSize(width: side, height: side), flipped: true) { rect in
            guard let ctx = NSGraphicsContext.current?.cgContext, markStyle.pin.side > 0 else { return false }
            let pointScale = side / markStyle.pin.side, inset = markStyle.pin.rimWidth * pointScale
            let drop = PinTeardrop(number: number, agent: maker.isAgent, tip: CGPoint(x: rect.minX + inset, y: rect.maxY - inset), orientation: .upRight,
                                   side: side - 2 * inset, style: markStyle.pin)
            drop.drawFlat(in: ctx, maker: maker, resolved: resolved, face: PinFace(maker), pointScale: pointScale, markStyle: markStyle)
            return true
        }
    }

    // MARK: VoiceOver

    private func showPinElements(_ placement: PinPlacement) {
        let pins = core.drawing.pins.filter { $0.number > 0 }.sorted { $0.number < $1.number }
        pinUI.view = self
        pinUI.rotorOrder = pins.map(\.id)
        let kept = Set(pinUI.rotorOrder)
        pinUI.elements = pinUI.elements.filter { kept.contains($0.key) }
        for pin in pins {
            let element = pinUI.elements[pin.id] ?? PinElement()
            element.setAccessibilityParent(self)
            element.setAccessibilityRole(.button)
            element.setAccessibilityLabel(pin.spokenName)
            if let rect = anchor(of: pin.id, in: placement) { element.frameInEditor = rect }
            let id = pin.id
            element.press = { [weak self] in self?.openInView(id) }
            // The pin's popover opens, as a press opens it, and the resolve or the reopen is its own.
            let change: EditorCore.ComposerInput = pin.isResolved ? .reopen : .resolve
            element.setAccessibilityCustomActions([NSAccessibilityCustomAction(name: pin.isResolved ? "Reopen" : "Resolve") { [weak self] in
                self?.openInView(id)
                self?.handle(.composer(change))
                return true
            }])
            pinUI.elements[pin.id] = element
        }
    }

    override func accessibilityChildren() -> [Any]? {
        (super.accessibilityChildren() ?? []) + pinUI.rotorOrder.compactMap { pinUI.elements[$0] }
    }

    override func accessibilityCustomRotors() -> [NSAccessibilityCustomRotor] {
        [NSAccessibilityCustomRotor(label: "Pins", itemSearchDelegate: pinUI)]
    }

    override func accessibilityCustomActions() -> [NSAccessibilityCustomAction]? {
        guard core.isOpen else { return nil }
        let addPin = NSAccessibilityCustomAction(name: "Add Pin") { [weak self] in
            self?.handle(.addPin)
            return true
        }
        guard core.commentOffer != nil else { return [addPin] }
        let makeComment = NSAccessibilityCustomAction(name: Self.makeCommentLabel) { [weak self] in
            self?.handle(.makeComment)
            return true
        }
        return [makeComment, addPin]
    }
}

extension EditorPinUI: @preconcurrency NSAccessibilityCustomRotorItemSearchDelegate {
    func rotor(_ rotor: NSAccessibilityCustomRotor, resultFor search: NSAccessibilityCustomRotor.SearchParameters)
        -> NSAccessibilityCustomRotor.ItemResult? {
        let order = rotorOrder.compactMap { elements[$0] }
        guard !order.isEmpty else { return nil }
        let current = (search.currentItem?.targetElement as? PinElement).flatMap { element in order.firstIndex { $0 === element } }
        let next: Int
        switch (search.searchDirection, current) {
        case (.next, let index?): next = index + 1
        case (.previous, let index?): next = index - 1
        case (.next, nil): next = 0
        default: next = order.count - 1
        }
        // NSAccessibilityElement takes this protocol in Objective-C, which Swift does not see.
        guard order.indices.contains(next), let target = order[next] as AnyObject as? NSAccessibilityElementProtocol else { return nil }
        return NSAccessibilityCustomRotor.ItemResult(targetElement: target)
    }
}

/// A pin as VoiceOver reads it: "Pin 3, area, 2 comments". Pressing it opens the pin.
final class PinElement: NSAccessibilityElement {
    var press: (() -> Void)?
    /// Its teardrop or its cluster's capsule, in the editor's own flipped coordinates.
    var frameInEditor = CGRect.zero

    override func accessibilityFrame() -> NSRect {
        guard let editor = accessibilityParent() as? NSView else { return .zero }
        return NSAccessibility.screenRect(fromView: editor, rect: frameInEditor)
    }

    override func accessibilityPerformPress() -> Bool {
        press?()
        return press != nil
    }
}

/// How many pins have a number, and how many of those are open.
struct PinCount: Equatable {
    var all = 0
    var open = 0
}

final class PinListActions: NSObject {
    var pick: ((Pin.ID) -> Void)?

    @objc func picked(_ item: NSMenuItem) {
        if let id = item.representedObject as? Pin.ID { pick?(id) }
    }
}

extension EditorView: NSViewToolTipOwner {
    /// The words of the comment offer's tooltip, the one rect `showOfferToolTip` adds.
    func view(_ view: NSView, stringForToolTip tag: NSView.ToolTipTag, point: NSPoint, userData data: UnsafeMutableRawPointer?) -> String {
        Self.makeCommentLabel
    }
}
