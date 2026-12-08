import AppKit

/// The card a pin grows into in the editor while the pointer rests on it: the teardrop, rim and all,
/// widened into a card whose tip stays its square corner unless the card turned away from an edge. Its
/// top line holds the avatar of whoever wrote the first comment, their name and how long ago, as a
/// comment's top line in the popover does. Under it are the comment's first line and how many replies
/// it has. It goes back into the teardrop when the pointer leaves the pin and the card. A press on it is a
/// press on its pin, so a click opens the pin's popover. VoiceOver reads the pin itself.
/// It draws in a borderless panel of its own, a child of the editor's window, so it reaches past the
/// picture's frame over whatever is beside the editor, as the pin's popover does.
@MainActor
final class PinHoverCard: NSView {
    let pin: Pin.ID
    /// The window the card draws in, as large as the card's whole growth and its shadow.
    private let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
    private let room = PinCardRoom()
    /// A close that came while a press on the panel was down: the card is hidden, and the panel stays
    /// until the release so the rest of the press still reaches it.
    private var closesAfterPress = false
    private let clip = FlippedView()
    private let glass = NSVisualEffectView()
    private let content = FlippedView()
    private let rim = PinGelRim()
    /// The teardrop's body, which the card starts as and which fades into the glass as it grows.
    private let fill = PinGelBody()
    /// The pin's number or logo, as its teardrop in the editor wears it, which fades as the card grows.
    private let face = PinLayer(scale: 2, body: false)
    private let faceHolder = FlippedView()
    private let avatar = NSImageView()
    private let name = NSTextField(labelWithString: ""), time = NSTextField(labelWithString: "")
    private let firstLine = NSTextField(labelWithString: ""), replies = NSTextField(labelWithString: "")
    /// `start` is the teardrop's square, which the card grows from, `body` that square widened by its rim,
    /// whose radius the card's corners take, and `room` the panel's rect. All are in the editor's coordinates.
    private var shown: (words: Words, maker: PinMaker, start: CGRect, body: CGRect, card: CGRect, room: CGRect)?
    private var rimColors: (color: SRGB, deep: SRGB?)?
    private var fillLook: (tint: PinGel.Tint, dome: CGFloat, sharp: PinGel.Corner)?
    private var shadowOpacity: Float = 0
    /// Whether the card is growing, or grown, rather than going back into its teardrop.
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
    private var tipCorner = (right: false, bottom: true), sharp = true
    private lazy var growth = Tween(initial: 0) { [weak self] progress in
        self?.grow(to: progress)
        self?.cover()
    }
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
        clip.addSubview(fill)
        clip.addSubview(content)
        addSubview(clip)
        faceHolder.wantsLayer = true
        faceHolder.layer?.addSublayer(face.root)
        addSubview(faceHolder)
        addSubview(rim)
        content.addSubview(avatar)
        avatar.imageScaling = .scaleProportionallyUpOrDown
        avatar.wantsLayer = true
        time.textColor = .secondaryLabelColor
        replies.textColor = .secondaryLabelColor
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

    /// Shows `pin` growing out of `teardrop`, as the editor places it in `editor`'s coordinates, its gel
    /// tinted `tint`. The card starts as the teardrop, covers it and its rim, and reaches the way the body
    /// faces from the tip, past the editor's frame if need be, or the other way on an axis where that would
    /// leave the screen's visible frame and the other way would not.
    func show(_ pin: Pin, teardrop: PinTeardrop, tint: PinGel.Tint, in editor: NSView) {
        guard let window = editor.window else { return }
        let square = teardrop.square, orientation = teardrop.orientation
        closesAfterPress = false
        pendingClose?.cancel()
        pendingClose = nil
        growing = true
        panel.alphaValue = 1
        watchPointer()
        let onScreen = window.convertToScreen(editor.convert(square, to: nil))
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(CGPoint(x: onScreen.midX, y: onScreen.midY)) }) ?? window.screen else { return }
        let bounds = editor.convert(window.convertFromScreen(screen.visibleFrame), from: nil)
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
        var right = facesRight, up = facesUp
        if right, body.minX + size.width > bounds.maxX, body.maxX - size.width >= bounds.minX { right = false }
        else if !right, body.maxX - size.width < bounds.minX, body.minX + size.width <= bounds.maxX { right = true }
        if up, body.maxY - size.height < bounds.minY, body.minY + size.height <= bounds.maxY { up = false }
        else if !up, body.minY + size.height > bounds.maxY, body.maxY - size.height >= bounds.minY { up = true }
        let card = CGRect(x: right ? body.minX : body.maxX - size.width, y: up ? body.maxY - size.height : body.minY,
                          width: size.width, height: size.height)
        let shadowRoom = Self.shadowRoom(ui)
        let room = body.union(card).insetBy(dx: -shadowRoom, dy: -shadowRoom)
        let panelFrame = window.convertToScreen(editor.convert(room, to: nil))
        if panel.frame != panelFrame { panel.setFrame(panelFrame, display: false) }
        if panel.parent !== window {
            window.addChildWindow(panel, ordered: .above)
            orderedInAt = CACurrentMediaTime()
        }
        rimColors = (PinShading.color(of: pin.maker, resolved: pin.isResolved, markStyle: ui.markStyle),
                     PinShading.deepColor(of: pin.maker, resolved: pin.isResolved, markStyle: ui.markStyle))
        guard shown.map({ $0.words != words || $0.maker != pin.maker || $0.start != square || $0.body != body || $0.card != card }) ?? true else {
            grow(to: growth.value)
            growth.animate(to: 1, duration: Settings.shared.motionUI.pinHoverDuration)
            return
        }
        tipCorner = (right: !right, bottom: up)
        sharp = right == facesRight && up == facesUp
        shown = (words, pin.maker, square, body, card, room)
        content.frame.size = card.size
        grow(to: growth.value)
        growth.animate(to: 1, duration: Settings.shared.motionUI.pinHoverDuration)
    }

    /// A press on the panel, on screen, and whether it began on the card.
    var onPress: ((FlightPress.Event, _ onCard: Bool) -> Void)? {
        get { room.onPress }
        set { room.onPress = newValue }
    }

    /// The teardrop's square, in the editor's coordinates.
    var teardrop: CGRect? { shown?.start }

    /// Whether `point`, in the editor's coordinates, is on the card as it is drawn now, growing or going.
    func covers(_ point: CGPoint) -> Bool {
        guard panel.isVisible, panel.alphaValue > 0, let shown else { return false }
        return frame.offsetBy(dx: shown.room.minX, dy: shown.room.minY).contains(point)
    }

    /// Whether the card is on screen, growing, grown or going back into its teardrop.
    var isOnScreen: Bool { panel.isVisible && panel.alphaValue > 0 && superview != nil }

    /// Goes back into the teardrop, hands the teardrop back to the editor, then goes off the screen.
    func leave() {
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

    /// Sets the words and the avatar, lays them out across a card `width` wide, and answers the card's
    /// size, at least `least` tall. The words start under the name, as a comment's do in the popover.
    private func measure(_ words: Words, maker: PinMaker, width: CGFloat, least: CGFloat) -> CGSize {
        let ui = Settings.shared.data.ui, inset = ui.pinPopoverInset, gap = ui.pinNameGap, side = ui.pinAvatarSize
        name.stringValue = words.name
        time.stringValue = words.time ?? ""
        firstLine.stringValue = words.firstLine
        replies.stringValue = words.footnote ?? ""
        replies.isHidden = words.footnote == nil
        avatar.frame = CGRect(x: inset, y: inset, width: side, height: side)
        avatar.layer?.cornerRadius = side / 2
        Self.paint(avatar, as: maker)
        let column = max(width - 2 * inset, 0), afterAvatar = inset + PinPopover.wordsIndent
        let wordsWidth = max(column - PinPopover.wordsIndent, 0)
        let nameSize = name.fittingSize, nameWidth = min(nameSize.width, wordsWidth)
        name.frame = CGRect(x: afterAvatar, y: avatar.frame.midY - nameSize.height / 2, width: nameWidth, height: nameSize.height)
        let timeSize = time.fittingSize
        let timeTop = name.frame.minY + name.firstBaselineOffsetFromTop - time.firstBaselineOffsetFromTop
        time.frame = CGRect(x: name.frame.maxX + gap, y: timeTop, width: max(inset + column - name.frame.maxX - gap, 0), height: timeSize.height)
        let topLine = max(avatar.frame.maxY, name.frame.maxY)
        firstLine.frame = CGRect(x: afterAvatar, y: topLine + ui.pinWordsGap, width: wordsWidth, height: firstLine.fittingSize.height)
        var bottom = firstLine.frame.maxY
        if words.footnote != nil {
            replies.frame = CGRect(x: afterAvatar, y: bottom + ui.pinHoverRowGap, width: wordsWidth, height: replies.fittingSize.height)
            bottom = replies.frame.maxY
        }
        return CGSize(width: width, height: max(least, bottom + inset))
    }

    /// The card's fonts and its shadow, as the tweaks say now.
    private func wearLook(_ ui: UITweaks) {
        name.font = ui.pinHoverNameFont
        time.font = ui.pinDetailFont
        firstLine.font = ui.pinWordsFont
        replies.font = ui.pinDetailFont
        shadowOpacity = Float(min(max(ui.pinHoverShadowOpacity, 0), 1))
        layer?.shadowRadius = ui.pinHoverShadowRadius
        layer?.shadowOffset = CGSize(width: 0, height: -ui.pinHoverShadowOffset)
    }

    /// How far the panel reaches past the card on every side, so the card's shadow is not cut off.
    private static func shadowRoom(_ ui: UITweaks) -> CGFloat {
        max(24, 2 * (ui.pinHoverShadowRadius + abs(ui.pinHoverShadowOffset)))
    }

    /// The card `progress` of the way from the teardrop to its whole size. It starts as the teardrop, its
    /// fill and number on, and as it grows the fill gives way to the glass, the rim comes in, the number
    /// goes, and the card's rows come in from the top, the writer first.
    private func grow(to progress: CGFloat) {
        guard let shown else { return }
        let p = min(max(progress, 0), 1)
        func mix(_ a: CGFloat, _ b: CGFloat) -> CGFloat { a + (b - a) * p }
        func ramp(_ from: CGFloat, _ to: CGFloat) -> CGFloat { min(max((p - from) / (to - from), 0), 1) }
        frame = CGRect(x: mix(shown.start.minX, shown.card.minX) - shown.room.minX, y: mix(shown.start.minY, shown.card.minY) - shown.room.minY,
                       width: mix(shown.start.width, shown.card.width), height: mix(shown.start.height, shown.card.height))
        let radius = mix(shown.start.height / 2, shown.body.height / 2), corner = sharp ? tipCorner : nil
        for view in [clip, faceHolder] as [NSView] { view.frame = bounds }
        content.frame.origin = CGPoint(x: tipCorner.right ? bounds.width - shown.card.width : 0, y: 0)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        face.root.position = CGPoint(x: -(shown.room.minX + frame.minX), y: -(shown.room.minY + frame.minY))
        layer?.shadowOpacity = shadowOpacity * Float(ramp(0, 0.35))
        layer?.shadowPath = Self.outline(of: CGRect(origin: .zero, size: bounds.size), radius: radius, sharp: corner)
        Self.cut(glass, to: bounds.size, radius: radius, sharp: corner)
        CATransaction.commit()
        glass.alphaValue = ramp(0, 0.35)
        fill.alphaValue = 1 - ramp(0.03, 0.35)
        fill.isHidden = fill.alphaValue == 0
        if let fillLook {
            fill.wear(fillLook.tint, dome: fillLook.dome, radius: radius, sharp: fillLook.sharp, frame: bounds)
            // A card turned away from an edge grows away from the teardrop's tip, and its glass has no square
            // corner, so the body's square corner rounds as the body fades.
            fill.cut(to: sharp ? nil : Self.outline(of: CGRect(origin: .zero, size: bounds.size), radius: radius, corner: fillLook.sharp,
                                                    cornerRadius: radius * ramp(0, 0.35)))
        }
        if let rimColors {
            rim.wear(rimColors.color, deep: rimColors.deep, radius: radius, sharp: corner.map { PinGel.Corner(right: $0.right, bottom: $0.bottom) },
                     frame: bounds)
        }
        rim.alphaValue = ramp(0, 0.3)
        faceHolder.alphaValue = 1 - ramp(0, 0.2)
        for label in [avatar, name, time] as [NSView] { label.alphaValue = ramp(0.2, 0.7) }
        firstLine.alphaValue = ramp(0.3, 0.8)
        replies.alphaValue = ramp(0.4, 0.9)
    }
}

/// A view whose y runs down, as the card's does, so the words are laid out from the top.
private final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}
