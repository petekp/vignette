import AppKit

/// The card a pin opens in the editor while the pointer rests on it: a card with the teardrop's rim, whose
/// corner at the teardrop's tip is square unless the card turned away from an edge. It opens over the
/// teardrop as a popover does, growing from `ui.pinHoverFrom` of its size about the tip as it fades in. Its
/// top line holds the avatar of whoever wrote the first comment, their name and how long ago, as a
/// comment's top line in the popover does. Under it are the comment's first line and how many replies
/// it has. It closes the same way back when the pointer leaves the pin and the card. A press on it is a
/// press on its pin, so a click opens the pin's popover. VoiceOver reads the pin itself.
/// It draws in a borderless panel of its own, a child of the editor's window, so it reaches past the
/// picture's frame over whatever is beside the editor, as the pin's popover does.
@MainActor
final class PinHoverCard: NSView {
    let pin: Pin.ID
    /// The window the card draws in, as large as the card, the teardrop and the card's shadow.
    private let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
    private let room = PinCardRoom()
    /// A close that came while a press on the panel was down: the card is hidden, and the panel stays
    /// until the release so the rest of the press still reaches it.
    private var closesAfterPress = false
    let clip = FlippedView()
    let glass = NSVisualEffectView()
    let content = FlippedView()
    let rim = PinGelRim()
    /// The pin's teardrop, its gel body and its number or logo, drawn under the card as the editor draws it,
    /// while the editor leaves its own out.
    let teardropView = FlippedView()
    let fill = PinGelBody()
    let face = PinLayer(scale: 2, body: false)
    let faceHolder = FlippedView()
    let avatar = NSImageView()
    let name = NSTextField(labelWithString: ""), time = NSTextField(labelWithString: "")
    let firstLine = NSTextField(labelWithString: ""), replies = NSTextField(labelWithString: "")
    /// `start` is the teardrop's square, `body` that square widened by its rim,
    /// whose radius the card's corners take, and `room` the panel's rect. All are in the editor's coordinates.
    private(set) var shown: (words: Words, maker: PinMaker, start: CGRect, body: CGRect, card: CGRect, room: CGRect)?
    private(set) var rimColors: (color: SRGB, deep: SRGB?)?
    private(set) var fillLook: (tint: PinGel.Tint, dome: CGFloat, sharp: PinGel.Corner)?
    private(set) var shadowOpacity: Float = 0
    /// Whether the card is opening, or open, rather than closing.
    private var growing = false
    /// Whether the card draws its pin's teardrop, which the editor leaves out meanwhile.
    private(set) var coversTeardrop = false
    /// Called when the card starts or stops drawing its pin's teardrop.
    var onCovering: (() -> Void)?
    private var pendingClose: DispatchWorkItem?
    /// When the panel last came on screen.
    private var orderedInAt: CFTimeInterval = 0
    /// The card's corner at the teardrop's tip: on its right, at its bottom. It is drawn square unless
    /// the card turned away from an edge of the view.
    private(set) var tipCorner = (right: false, bottom: true), sharp = true
    /// The teardrop's tip, in the card's coordinates, which the card opens from.
    private(set) var tip = CGPoint.zero
    private lazy var growth = Tween(initial: 0, ticks: .inkClock) { [weak self] progress in
        guard let self else { return }
        stepFade()
        reveal(progress, opacity: fade.value)
        cover()
    }
    /// How far the card has faded in, and when that last moved. It moves evenly over `pinHoverDuration`,
    /// while `growth`'s spring covers half its travel in the first quarter of that time, so the card turns
    /// opaque as it grows instead of before.
    private var fade: (value: CGFloat, at: CFTimeInterval) = (0, 0)
    /// Called with each move of the pointer while the card is on screen, over this app's windows or any
    /// other app's.
    var onPointerMoved: ((NSEvent) -> Void)?
    private var pointerWatch: [Any] = []

    init(pin: Pin.ID) {
        self.pin = pin
        super.init(frame: .zero)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        // `ignoresMouseEvents` is never set: once set either way, the panel takes or passes every press
        // over its whole rect, whatever its pixels.
        // Above the stack's column (`.statusBar`), as the toolbar is, so a card reaching past the frame
        // is not under the stack's cards.
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.animationBehavior = .none
        panel.isReleasedWhenClosed = false
        panel.setAccessibilityElement(false)
        room.card = self
        panel.contentView = room
        room.addSubview(teardropView)
        room.addSubview(self)
        wantsLayer = true
        layer?.shadowColor = NSColor.black.cgColor
        clip.clipsToBounds = true
        clip.autoresizingMask = [.width, .height]
        glass.material = .popover
        glass.blendingMode = .behindWindow
        glass.state = .active
        glass.autoresizingMask = [.width, .height]
        glass.wantsLayer = true
        clip.addSubview(glass)
        clip.addSubview(content)
        addSubview(clip)
        addSubview(rim)
        faceHolder.wantsLayer = true
        faceHolder.layer?.addSublayer(face.root)
        teardropView.addSubview(fill)
        teardropView.addSubview(faceHolder)
        content.addSubview(avatar)
        avatar.imageScaling = .scaleProportionallyUpOrDown
        avatar.wantsLayer = true
        for label in [name, time, firstLine, replies] {
            label.lineBreakMode = .byTruncatingTail
            label.maximumNumberOfLines = 1
            content.addSubview(label)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func isAccessibilityElement() -> Bool { false }
    override func accessibilityChildren() -> [Any]? { [] }

    /// Opens `pin`'s card over `teardrop`, as the editor places it in `editor`'s coordinates, its gel
    /// tinted `tint`. The card covers the teardrop and its rim, and reaches the way the body
    /// faces from the tip, past the editor's frame if need be, or the other way on an axis where that would
    /// leave the screen's visible frame, or `stackRoom`, the part of it beside the stack's column, and the
    /// other way would not. Beside the stack an open card keeps the way it faces while it fits, since the
    /// column's edge moves as the picture zooms.
    func show(_ pin: Pin, teardrop: PinTeardrop, tint: PinGel.Tint, room stackRoom: CGRect? = nil, in editor: NSView) {
        guard let window = editor.window else { return }
        let square = teardrop.square, orientation = teardrop.orientation
        closesAfterPress = false
        pendingClose?.cancel()
        pendingClose = nil
        if !growing { fade.at = CACurrentMediaTime() }
        growing = true
        panel.alphaValue = 1
        watchPointer()
        let onScreen = window.convertToScreen(editor.convert(square, to: nil))
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(CGPoint(x: onScreen.midX, y: onScreen.midY)) }) ?? window.screen else { return }
        let bounds = stackRoom ?? editor.convert(window.convertFromScreen(screen.visibleFrame), from: nil)
        let words = Words(pin, now: Date()), ui = Settings.shared.data.ui, style = ui.markStyle.pin
        wearLook(ui)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        face.setScale(window.backingScaleFactor)
        face.show(teardrop, maker: pin.maker, resolved: pin.isResolved, face: PinFace(pin.maker), answeringAgent: pin.answeringAgent,
                  pointScale: 1, markStyle: ui.markStyle)
        CATransaction.commit()
        let teardropTip = PinGel.Corner(right: teardrop.tip.x > square.midX, bottom: teardrop.tip.y > square.midY)
        fillLook = (tint, square.height / 2 * style.gelDome, teardropTip)
        let rim = style.side > 0 ? square.height * style.rimWidth / style.side : 0
        let body = square.insetBy(dx: -(rim + ui.pinHoverPastRim), dy: -(rim + ui.pinHoverPastRim))
        let size = measure(words, maker: pin.maker, width: max(ui.pinHoverWidth, body.width), least: body.height)
        let facesRight = orientation == .upRight || orientation == .downRight, facesUp = orientation == .upRight || orientation == .upLeft
        let opensAgain = stackRoom != nil && isOnScreen && shown != nil
        var right = opensAgain ? !tipCorner.right : facesRight, up = facesUp
        if right, body.minX + size.width > bounds.maxX, body.maxX - size.width >= bounds.minX { right = false }
        else if !right, body.maxX - size.width < bounds.minX, body.minX + size.width <= bounds.maxX { right = true }
        if up, body.maxY - size.height < bounds.minY, body.minY + size.height <= bounds.maxY { up = false }
        else if !up, body.minY + size.height > bounds.maxY, body.maxY - size.height >= bounds.minY { up = true }
        let card = CGRect(x: right ? body.minX : body.maxX - size.width, y: up ? body.maxY - size.height : body.minY,
                          width: size.width, height: size.height)
        let shadowRoom = Self.shadowRoom(ui)
        // AppKit puts a window on whole points. Laid out from the rounded frame, the card's teardrop lands on the
        // pixels the editor's teardrop is on.
        let panelFrame = window.convertToScreen(editor.convert(body.union(card).insetBy(dx: -shadowRoom, dy: -shadowRoom), to: nil)).integral
        let room = editor.convert(window.convertFromScreen(panelFrame), from: nil)
        if panel.frame != panelFrame { panel.setFrame(panelFrame, display: false) }
        if panel.parent !== window {
            window.addChildWindow(panel, ordered: .above)
            orderedInAt = CACurrentMediaTime()
        }
        rimColors = (PinShading.color(of: pin.maker, resolved: pin.isResolved, markStyle: ui.markStyle),
                     PinShading.deepColor(of: pin.maker, resolved: pin.isResolved, markStyle: ui.markStyle))
        guard shown.map({ $0.words != words || $0.maker != pin.maker || $0.start != square || $0.body != body || $0.card != card || $0.room != room }) ?? true else {
            reveal(growth.value, opacity: fade.value)
            growth.animate(to: 1, duration: Settings.shared.motionUI.pinHoverDuration)
            return
        }
        tipCorner = (right: !right, bottom: up)
        sharp = right == facesRight && up == facesUp
        tip = CGPoint(x: teardrop.tip.x - card.minX, y: teardrop.tip.y - card.minY)
        shown = (words, pin.maker, square, body, card, room)
        content.frame.size = card.size
        layOut()
        reveal(growth.value, opacity: fade.value)
        growth.animate(to: 1, duration: Settings.shared.motionUI.pinHoverDuration)
    }

    /// Tints the card's teardrop `tint`, as the edge of the editor's teardrop under it fades.
    func wear(_ tint: PinGel.Tint) {
        guard let look = fillLook, look.tint != tint, let shown else { return }
        fillLook = (tint, look.dome, look.sharp)
        fill.wear(tint, dome: look.dome, radius: shown.start.height / 2, sharp: look.sharp, frame: teardropView.bounds)
    }

    /// A press on the panel, on screen, and whether it began on the card.
    var onPress: ((FlightPress.Event, _ onCard: Bool) -> Void)? {
        get { room.onPress }
        set { room.onPress = newValue }
    }

    /// The teardrop's square, in the editor's coordinates.
    var teardrop: CGRect? { shown?.start }

    /// Whether `point`, in the editor's coordinates, is on the card, opening, open or closing.
    func covers(_ point: CGPoint) -> Bool {
        guard panel.isVisible, panel.alphaValue > 0, let shown else { return false }
        return frame.offsetBy(dx: shown.room.minX, dy: shown.room.minY).contains(point)
    }

    /// Whether the card is on screen, opening, open or closing.
    var isOnScreen: Bool { panel.isVisible && panel.alphaValue > 0 && superview != nil }

    /// Closes the way it opened, hands the teardrop back to the editor, then goes off the screen.
    func leave() {
        if growing { fade.at = CACurrentMediaTime() }
        growing = false
        growth.animate(to: 0, duration: Settings.shared.motionUI.pinHoverDuration) { [weak self] in self?.handBack() }
    }

    /// Goes off the screen at once.
    func close() {
        pendingClose?.cancel()
        pendingClose = nil
        growing = false
        growth.stop()
        stopWatchingPointer()
        if room.pressing {
            panel.alphaValue = 0
            closesAfterPress = true
        } else {
            panel.parent?.removeChildWindow(panel)
            panel.orderOut(nil)
            removeFromSuperview()
        }
        uncover()
    }

    /// How long the card stays on screen as the teardrop after the editor draws the teardrop again. The
    /// card and the editor draw in two windows, which can reach the screen a frame apart, so for that time
    /// both draw the same teardrop instead of neither drawing it.
    private static let handOver: TimeInterval = 0.05

    private func handBack() {
        let close = DispatchWorkItem { [weak self] in
            guard let self, !self.growing else { return }
            self.close()
        }
        pendingClose = close
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.handOver, execute: close)
        uncover()
    }

    /// How long after its panel comes on screen the card waits before taking the teardrop from the editor,
    /// so the panel's first frame, which draws the teardrop, is not the frame the editor leaves it out.
    private static let firstFrame: TimeInterval = 1.0 / 60

    /// Takes the teardrop from the editor once the card has drawn it on screen. The card covers the
    /// teardrop from then on, so a frame where the editor still draws it does not show.
    private func cover() {
        guard growing, !coversTeardrop, isOnScreen else { return }
        let early = orderedInAt + Self.firstFrame - CACurrentMediaTime()
        guard early <= 0 else {
            DispatchQueue.main.asyncAfter(deadline: .now() + early) { [weak self] in self?.cover() }
            return
        }
        coversTeardrop = true
        onCovering?()
    }

    /// Moves `fade` toward open or closed by the time since it last moved.
    private func stepFade() {
        let now = CACurrentMediaTime(), duration = Settings.shared.motionUI.pinHoverDuration
        let step = duration > 0 ? CGFloat((now - fade.at) / duration) : 1
        fade = (growing ? min(fade.value + step, 1) : max(fade.value - step, 0), now)
    }

    private func uncover() {
        guard coversTeardrop else { return }
        coversTeardrop = false
        onCovering?()
    }

    func pressEnded() {
        if closesAfterPress { close() }
    }

    /// The panel takes the moves over the card from the editor's window, so the editor's own mouse
    /// events cannot say where the pointer went after it left the card.
    private func watchPointer() {
        guard pointerWatch.isEmpty, onPointerMoved != nil else { return }
        let moved: (NSEvent) -> Void = { [weak self] event in MainActor.assumeIsolated { self?.onPointerMoved?(event) } }
        if let global = NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved, handler: moved) { pointerWatch.append(global) }
        if let local = NSEvent.addLocalMonitorForEvents(matching: .mouseMoved, handler: { event in moved(event); return event }) {
            pointerWatch.append(local)
        }
    }

    private func stopWatchingPointer() {
        pointerWatch.forEach(NSEvent.removeMonitor)
        pointerWatch = []
    }

    /// The card's fonts, its small words' colour and its shadow, as the tweaks say now.
    private func wearLook(_ ui: UITweaks) {
        name.font = ui.pinHoverNameFont
        time.font = ui.pinDetailFont
        time.textColor = ui.pinDetailColor
        firstLine.font = ui.pinWordsFont
        replies.font = ui.pinDetailFont
        replies.textColor = ui.pinDetailColor
        shadowOpacity = Float(min(max(ui.pinHoverShadowOpacity, 0), 1))
        layer?.shadowRadius = ui.pinHoverShadowRadius
        layer?.shadowOffset = CGSize(width: 0, height: -ui.pinHoverShadowOffset)
    }
}

/// A view whose y runs down, as the card's does, so the words are laid out from the top.
final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}
