import AppKit

extension EditorView {
    /// The hovered pin with a number, drawn on its own, while no popover, menu or drag is under way:
    /// the one that opens its card.
    /// A new card waits until the pointer has rested on its pin for `ui.pinHoverWait`, so a pointer that
    /// only crosses a pin grows no card. A pointer back on a pin whose card is going turns it round at once.
    func hoverCardPin(_ placement: PinPlacement) -> Pin.ID? {
        // A going card's panel takes the pointer from the editor, so the core does not see its pin hovered.
        let goingCard = pinUI.cards.allObjects.first { $0 !== pinUI.hoverCard && $0.isOnScreen && pointerIsOnTeardrop(of: $0) }
        let hovered: Pin.ID? = if let card = pinUI.hoverCard, pointerIsOn(card) { card.pin }
            else if let goingCard { goingCard.pin }
            else if case .pin(let id)? = core.hover { id } else { nil }
        if pinUI.pressedPin != hovered { pinUI.pressedPin = nil }
        if pinUI.cardWait?.pin != hovered { pinUI.cardWait = nil }
        let quiet = core.isOpen && core.composer == nil && core.gesture == nil && pinUI.list == nil
        guard quiet, let id = hovered, id != pinUI.pressedPin, let pin = core.pin(id), pin.number > 0,
              placement.drops.contains(where: { $0.id == id }) else { return nil }
        guard pinUI.hoverCard?.pin == id || goingCard?.pin == id || hasRested(on: id) else { return nil }
        return id
    }

    /// Whether the pointer has rested on pin `id` for `ui.pinHoverWait`. Until it has, a timer asks again
    /// when it will have.
    private func hasRested(on id: Pin.ID) -> Bool {
        if let held = pinUI.cardWait, held.pin == id { return held.rested }
        let wait = Settings.shared.data.ui.pinHoverWait
        guard wait > 0 else { return true }
        let timer = Timer.scheduledTimer(withTimeInterval: wait, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.pinUI.cardWait?.pin == id else { return }
                self.pinUI.cardWait?.rested = true
                self.showPins()
            }
        }
        pinUI.cardWait = (id, timer, false)
        return false
    }

    func showHoverCard(_ carded: Pin.ID?) {
        guard let id = carded, let pin = core.pin(id), let teardrop = pinUI.pins.raisedTeardrop(of: id) else {
            // The card goes back into its teardrop when the pointer leaves the pin. A press, an open popover
            // or a parked editor takes it away at once, so it never lingers over the popover or the flight.
            if core.isOpen, core.composer == nil, core.gesture == nil { pinUI.hoverCard?.leave() } else { pinUI.cards.allObjects.forEach { $0.close() } }
            pinUI.hoverCard = nil
            return
        }
        if pinUI.hoverCard?.pin != id, let going = pinUI.cards.allObjects.first(where: { $0.pin == id && $0.isOnScreen }) {
            pinUI.hoverCard?.leave()
            pinUI.hoverCard = going
        } else if pinUI.hoverCard?.pin != id {
            pinUI.hoverCard?.leave()
            let card = PinHoverCard(pin: id)
            card.onPress = { [weak self, weak card] event, onCard in
                guard let self, let card else { return }
                self.relay(event, onCard: onCard, from: card)
            }
            card.onPointerMoved = { [weak self] event in
                guard let self else { return }
                self.pointerMovedWhileCarded(event)
                if self.pinUI.pins.warmth.isOnPin { self.pinUI.pins.warmth.pointerMoved() }
            }
            card.onCovering = { [weak self, weak card] in
                guard let self, let card else { return }
                self.pinUI.coveringCards[ObjectIdentifier(card)] = card.coversTeardrop ? card.pin : nil
                self.showPins()
            }
            pinUI.hoverCard = card
            pinUI.cards.add(card)
        }
        pinUI.hoverCard?.show(pin, teardrop: teardrop.shape, glass: teardrop.glass, behind: pinUI.pins.behindTeardrop(at: teardrop.shape.square.origin),
                                 room: roomBesideStack, in: self)
    }

    func press(_ event: NSEvent) {
        let doubleClickOnCard = event.clickCount > 1 && pinUI.cardClick?.contains(event.locationInWindow) == true
        pinUI.cardClick = nil
        if doubleClickOnCard { return }
        handle(.pointerPressed(pointer(event), clickCount: event.clickCount), event: event)
        if case .pin(let id)? = core.hover { pinUI.pressedPin = id }
    }

    /// A press on a pin's card is a press on its teardrop, which the card covers: a click opens the pin's
    /// popover with any tool, and a drag moves the pin. A press on the card's shadow lands where it is.
    private func relay(_ event: FlightPress.Event, onCard: Bool, from card: PinHoverCard) {
        if case .pressed = event.phase {
            let teardrop = onCard ? card.teardrop.map { convert(CGPoint(x: $0.midX, y: $0.midY), to: nil) } : nil
            pinUI.cardPress = (card, event.screen, teardrop.flatMap { window?.convertPoint(toScreen: $0) })
        }
        guard let press = pinUI.cardPress else { return }
        var relayed = event
        if let pin = press.pin {
            relayed.screen = CGPoint(x: pin.x + event.screen.x - press.origin.x, y: pin.y + event.screen.y - press.origin.y)
        }
        take(relayed)
        switch event.phase {
        case .pressed:
            if press.pin != nil {
                pinUI.pressedPin = card.pin
                pinUI.cardClick = window.map { NSRect(origin: $0.convertPoint(fromScreen: event.screen), size: .zero).insetBy(dx: -4, dy: -4) }
            }
        case .dragged:
            pinUI.cardClick = nil
        case .released:
            pinUI.cardPress = nil
        }
    }

    /// Tells the core where the pointer is after a move the editor's window did not hear itself, made while a
    /// card is on screen. Anywhere but over the editor's window is away from the editor, the card included.
    private func pointerMovedWhileCarded(_ event: NSEvent) {
        guard let window, event.window !== window, core.isOpen, core.gesture == nil else { return }
        let onScreen = NSEvent.mouseLocation
        let point = convert(window.convertPoint(fromScreen: onScreen), from: nil)
        let overEditor = bounds.contains(point) && NSWindow.windowNumber(at: onScreen, belowWindowWithWindowNumber: 0) == window.windowNumber
        if overEditor {
            handle(.pointerMoved(EditorCore.Pointer(location: imagePoint(forViewPoint: point), modifiers: Self.modifiers(event), time: event.timestamp)))
        } else {
            handle(.pointerExited)
        }
    }

    private func pointerIsOn(_ card: PinHoverCard) -> Bool {
        guard let window else { return false }
        return card.covers(convert(window.mouseLocationOutsideOfEventStream, from: nil))
    }

    private func pointerIsOnTeardrop(of card: PinHoverCard) -> Bool {
        guard let window, let teardrop = card.teardrop else { return false }
        return teardrop.contains(convert(window.mouseLocationOutsideOfEventStream, from: nil))
    }
}
