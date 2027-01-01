import AppKit

extension EditorView {
    func showComposer(_ composer: EditorCore.Composer?) {
        guard let composer, let pin = core.pin(composer.pin), let around = surroundings(of: pin.id, in: core.pinPlacement) else {
            closeComposer()
            return
        }
        let live = pinUI.live?(pin) ?? PinLiveComments()
        if let open = pinUI.composer, open.pin == pin.id {
            let openedAgain = composer.reopened > open.reopened
            open.update(pin, composer: composer, live: live)
            if openedAgain { bringIntoViewSoon(open) }
            return
        }
        closeComposer()
        if let closing = pinUI.closing, closing.pin == pin.id, closing.reopen(pin, composer: composer, live: live, around: around) {
            (pinUI.composer, pinUI.closing) = (closing, nil)
            return
        }
        let popover = PinPopover(pin: pin, composer: composer, live: live, send: { [weak self] input in self?.handle(.composer(input)) },
                                 zoom: { [weak self] request in self?.onZoom?(request) })
        pinUI.composer = popover
        popover.open(around, over: self)
        bringIntoViewSoon(popover)
    }

    private func closeComposer() {
        guard let popover = pinUI.composer else { return }
        pinUI.composer = nil
        pinUI.closing = popover
        popover.close { [weak self, weak popover] in
            guard let self, pinUI.closing === popover else { return }
            pinUI.closing = nil
        }
    }

    /// Its pin was opened while out of view. The picture moves a turn later, once the core has finished.
    private func bringIntoViewSoon(_ popover: PinPopover) {
        guard popover.window.isAway, !pinUI.isMovingToPin else { return }
        DispatchQueue.main.async { [weak self, weak popover] in
            guard let self, let popover, pinUI.composer === popover, popover.window.isAway else { return }
            bringIntoView(popover)
        }
    }

    /// A comment's delivery changed: the open popover says so.
    func refreshLiveComments() {
        guard pinUI.composer != nil else { return }
        showComposer(core.composer)
    }

    /// The editor came up on its screenshot: the first pin's popover opens, leaving the keys here.
    func openFirstPin() {
        handle(.composer(.openFirst))
    }

    // MARK: What it follows

    func followOpenPin(_ placement: PinPlacement, slides: Bool = false) {
        guard let open = pinUI.composer, let around = surroundings(of: open.pin, in: placement) else { return }
        open.window.follow(around, slides: slides)
    }

    /// The stack took another width or place at once: the popover slides clear of it.
    func stackChanged() {
        guard pinUI.composer != nil else { return }
        followOpenPin(core.pinPlacement, slides: true)
    }

    /// The toolbar moved, or its message box grew, by a step: the popover keeps clear of it.
    func toolbarMoved() {
        guard pinUI.composer != nil else { return }
        followOpenPin(core.pinPlacement)
    }

    /// What is around pin `id`, in the view's coordinates. An open pin is always a teardrop of its own.
    private func surroundings(of id: Pin.ID, in placement: PinPlacement) -> PinPopoverPlace.Surroundings? {
        guard let window, let drop = placement.drops.first(where: { $0.id == id }) else { return nil }
        let toView = toView
        func fromScreen(_ rect: NSRect) -> CGRect { convert(window.convertFromScreen(rect), from: nil) }
        let others = placement.drops.filter { $0.id != id }.map(\.square) + placement.clusters.map(\.frame)
        let hasRing = core.selection.contains(id) && core.areaPinCorners?.pin.id != id
        return PinPopoverPlace.Surroundings(
            screen: (window.screen ?? NSScreen.main).map { fromScreen($0.visibleFrame) } ?? bounds, frame: bounds,
            teardrop: drop.square.applying(toView), orientation: drop.orientation, pin: drop.tip.applying(toView),
            ring: hasRing ? core.markStyle.pin.gelRingReach : 0, area: drop.area?.applying(toView),
            blocks: (pinUI.neighbours?() ?? []).map(fromScreen),
            otherPins: others.map { $0.applying(toView).intersection(bounds) }.filter { !$0.isEmpty })
    }

    // MARK: While its pin is out of view

    /// Pans the picture just far enough to show the popover's pin, which brings the popover back.
    private func bringIntoView(_ popover: PinPopover) {
        guard let drop = core.pinPlacement.drops.first(where: { $0.id == popover.pin }) else { return }
        pinUI.onReveal?(drop.square.union(CGRect(origin: drop.tip, size: .zero)))
    }

    /// Before a step that would post words nobody can see: the hidden popover that holds some comes back instead.
    func bringsBackUnsentWords() -> Bool {
        guard let popover = pinUI.composer, popover.window.isAway, popover.hasUnsentWords else { return false }
        bringIntoView(popover)
        return true
    }

    /// Esc from a field outside the picture. True when the popover took it: it closed, or came back into view with unsent words.
    func escTakenByPopover() -> Bool {
        if bringsBackUnsentWords() { return true }
        guard let popover = pinUI.composer, !popover.window.isAway else { return false }
        handle(.composer(.close))
        return true
    }

    /// A key pressed on the picture while the open popover is out of view with its pin. True when it was
    /// for the popover, which comes back into view before any key reaches it.
    func hiddenPopoverTakes(_ event: NSEvent) -> Bool {
        guard let popover = pinUI.composer, popover.window.isAway, let key = Self.key(event) else { return false }
        switch HiddenPopoverKey(key, Self.modifiers(event), typing: popover.typesOnReturn, hasUnsentWords: popover.hasUnsentWords) {
        case .asOnPicture:
            return false
        case .closes(let alone):
            handle(.composer(.close))
            return alone
        case .comesBack:
            bringIntoView(popover)
        case .typesIn:
            bringIntoView(popover)
            popover.type(event)
        }
        return true
    }
}

/// What a key does while the open popover is out of view with its pin. No key reaches words that nobody
/// can see: one meant for them brings the popover back first, and one that would post or delete them only brings it back.
enum HiddenPopoverKey: Equatable {
    case asOnPicture
    case comesBack
    /// It comes back, and its field takes the key.
    case typesIn
    /// It holds nothing unsent, and closes. The key does nothing more when `alone`.
    case closes(alone: Bool)

    /// `typing`: the person was typing in the popover when its pin went.
    init(_ key: EditorCore.Key, _ modifiers: EditorCore.Modifiers, typing: Bool, hasUnsentWords: Bool) {
        let command = modifiers.contains(.command), breaksLine = !modifiers.isDisjoint(with: [.shift, .option])
        switch key {
        case .escape:
            self = hasUnsentWords ? .comesBack : .closes(alone: typing)
        case .returnKey where command || !breaksLine:
            self = hasUnsentWords ? .comesBack : .asOnPicture
        case .delete where !typing, .forwardDelete where !typing, .character("z") where !typing && command, .character("x") where !typing && command:
            self = hasUnsentWords ? .comesBack : .asOnPicture
        case _ where !typing:
            self = .asOnPicture
        case .character(let character) where command:
            self = "zxcva".contains(character) ? .typesIn : .asOnPicture
        default:
            self = .typesIn
        }
    }
}
