import AppKit

/// The popover beside an open pin: its comments, oldest first, each one a click away from being
/// edited and with a Delete of its own, and under them the composer, the field a comment is written in,
/// a capsule with its post button inside. A ✓ on the first comment resolves the pin, posting the
/// field's words first while it holds some. A resolved pin's popover opens on who resolved it, its
/// comments are muted, and its ✓ reopens it. Every change in it moves (`PinPopoverColumn`). Its keys
/// are the composer's (`EditorCore.ComposerInput`): Return posts, Shift+Return or Option+Return breaks
/// the line, Cmd+Return posts and finishes, and Esc posts and closes.
@MainActor
final class PinPopover: NSObject, NSPopoverDelegate, NSTextFieldDelegate {
    static var width: CGFloat { Settings.shared.data.ui.pinPopoverWidth }
    private static var inset: CGFloat { Settings.shared.data.ui.pinPopoverInset }
    /// The rows' width.
    static var rowWidth: CGFloat { width - 2 * inset }
    let pin: Pin.ID
    private let popover = NSPopover()
    private let controller = NSViewController()
    private let column: PinPopoverColumn
    let field = ComposerField()
    let post = NSButton()
    private var composer = NSView()
    /// Who resolved the pin, over its comments.
    let resolveControls: PinResolveControls
    /// The state the popover shows, set by `showState`.
    var shownState: (resolved: Pin.Resolution?, number: Int)?
    let send: (EditorCore.ComposerInput) -> Void
    var shown: (comments: [Pin.Comment], editing: Int?)?
    /// What the comments' deliveries say (`PinLiveComments`).
    var live = PinLiveComments()
    /// The rows over the composer, and the views they reuse from one change to the next.
    var rows: [NSView] = []
    var commentRows: [UUID: CommentRow] = [:]
    var separators: [String: NSView] = [:]
    var working: (client: AgentClient, row: NSView)?
    /// The comment that carries the ✓.
    weak var firstRow: CommentRow?
    /// The teardrop the popover hangs by, its pin's area and the room beside the stack, as last given.
    private var hangs: (teardrop: CGRect, area: CGRect?, room: CGRect?)?
    private var side = PinPopoverPlace.Side.right
    private weak var host: NSView?
    /// The edge AppKit was last asked for.
    private var edge = NSRectEdge.maxX
    /// How far the popover still is from its place after the stack came or changed beside it, whole at 1.
    private var slideFrom = CGVector.zero
    private lazy var slide = Tween(initial: 0) { [weak self] _ in
        guard let self else { return }
        place(at: popover.contentSize)
    }
    /// When the popover opened: each comment's time is said as of then, and holds still while it is open.
    let opened = Date()
    /// One line of the field's words, and the field's height, which grows with them up to
    /// `ui.pinComposerLines` lines.
    var lineHeight: CGFloat = 0
    var fieldHeight: NSLayoutConstraint?
    /// Where the capsule starts and how wide the field is. Both follow `composerIndent`, which is where
    /// the capsule is going, and `indentTween` moves them there.
    var capsuleLeading: NSLayoutConstraint?
    var fieldWidthConstraint: NSLayoutConstraint?
    var composerIndent = PinPopover.capsuleIndent(rowsShown: true)
    var indentTween: Tween?
    /// Closed by the core, so the popover's own close says nothing back.
    private var closing = false
    /// The view the popover opened from, which keeps the keys while `takesKeys` is false.
    private weak var keepsKeys: NSView?
    /// False while the popover the editor opened on its own leaves the keys with the editor, until
    /// the person acts on it.
    private var takesKeys: Bool

    /// `zoom` takes the editor's zoom keys while the field has the keys.
    init(pin: Pin, composer: EditorCore.Composer, live: PinLiveComments, send: @escaping (EditorCore.ComposerInput) -> Void,
         zoom: @escaping (EditorCore.ZoomRequest) -> Void) {
        self.pin = pin.id
        self.send = send
        let ui = Settings.shared.data.ui
        resolveControls = PinResolveControls(width: Self.rowWidth)
        takesKeys = composer.takesKeys
        column = PinPopoverColumn(width: Self.width, inset: Self.inset, spacing: ui.pinPopoverSpacing)
        super.init()
        field.isBezeled = false
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.textColor = .labelColor
        field.isEditable = true
        field.font = ui.pinWordsFont
        field.usesSingleLineMode = false
        field.cell?.wraps = true
        field.cell?.isScrollable = false
        field.lineBreakMode = .byWordWrapping
        // The field editor's clip view reaches 2 points above the field, so a field scrolled past
        // `ui.pinComposerLines` lines would show the bottom of the line above its first.
        field.clipsToBounds = true
        field.preferredMaxLayoutWidth = Self.fieldWidth(indent: composerIndent)
        field.delegate = self
        field.editor.offerWent = { [weak self] in
            guard let self, !closing else { return }
            sendDraft()
            fit(over: Settings.shared.motionUI.pinPopoverDuration)
        }
        field.setAccessibilityLabel(pin.number > 0 ? "Comment on pin \(pin.number)" : "Comment on new pin")
        column.commandReturn = { [weak self] in self?.sendWords(.finish) }
        column.zoom = zoom
        column.onHeight = { [weak self] height in
            self?.grow(to: CGSize(width: Self.width, height: height))
        }
        column.onSettle = { [weak self] in self?.commentRows.values.forEach { $0.readPointer() } }
        let size = ui.pinPostSize
        post.isBordered = false
        post.image = NSImage(systemSymbolName: "arrow.up.circle.fill", accessibilityDescription: "Post comment")?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: size * ui.pinPostSymbolSize, weight: .regular))
        post.imageScaling = .scaleProportionallyDown
        post.target = self
        post.action = #selector(postPressed)
        post.toolTip = "Post comment"
        self.composer = composerRow(postSize: size, padding: ui.pinFieldPadding)
        controller.view = column
        popover.contentViewController = controller
        popover.behavior = .applicationDefined
        popover.delegate = self
        update(pin, composer: composer, live: live)
    }

    /// Whether the popover moves as it opens and closes, as AppKit's do. The Comments lab, which makes its
    /// popovers again on every change of the tweaks, swaps them without it.
    var animates: Bool {
        get { popover.animates }
        set { popover.animates = newValue }
    }

    /// Opens by the pin's teardrop, `rect` in `view`, as `PinPopoverPlace` says from the pin's `area`
    /// and the room on the screen, or in `room`, the part of it beside the stack. With `takesKeys` false
    /// the keys stay with `view`'s window until the person acts on the popover.
    func show(from rect: CGRect, area: CGRect?, room: CGRect? = nil, of view: NSView) {
        let onScreen = view.window.map { $0.convertToScreen(view.convert(rect, to: nil)) }
        let screen = view.window?.screen?.visibleFrame
        let roomOnRight = onScreen.flatMap { drop in screen.map { drop.maxX + PinPopoverPlace.reach(popover.contentSize).width <= $0.maxX } } ?? true
        side = PinPopoverPlace.side(teardrop: rect, area: area, size: popover.contentSize, room: room, roomOnRight: roomOnRight)
        edge = side.edge
        hangs = (rect, area, room)
        host = view
        let place = PinPopoverPlace(side, teardrop: rect, area: area, size: popover.contentSize, room: room)
        popover.show(relativeTo: place.rect, of: view, preferredEdge: edge)
        field.window?.autorecalculatesKeyViewLoop = true
        guard takesKeys else {
            keepsKeys = view
            holdNoFocus()
            return
        }
        field.window?.makeFirstResponder(field)
    }

    func popoverDidShow(_ notification: Notification) {
        holdNoFocus()
    }

    /// Opened without the keys, the popover focuses none of its views, so with Full Keyboard Access
    /// on no comment shows a focus ring before the person moves there, and the view it opened from
    /// is the first responder again, so the tool letters and Esc reach the editor.
    private func holdNoFocus() {
        guard !takesKeys, let keepsKeys, let window = keepsKeys.window else { return }
        field.window?.makeFirstResponder(nil)
        window.makeKey()
        window.makeFirstResponder(keepsKeys)
    }

    /// A press on the picture took the keys, as a resize does: they come back to the field, with the
    /// caret or the selection where it was, where AppKit would select all the words.
    func takeKeys() {
        guard let window = field.window, popover.isShown else { return }
        window.makeKey()
        guard field.currentEditor() == nil else { return }
        window.makeFirstResponder(field)
        guard let editor = field.currentEditor() else { return }
        let length = (editor.string as NSString).length
        let kept = field.endedSelection ?? NSRange(location: length, length: 0)
        let location = min(kept.location, length)
        editor.selectedRange = NSRange(location: location, length: min(kept.length, length - location))
    }

    /// The pin's teardrop, and its area, moved with the zoom or a drag: the popover moves with them, and
    /// keeps to `room`. `sliding` when the stack came or changed beside it instead, and the popover moves
    /// to its new place on the stack's spring.
    func follow(_ rect: CGRect?, area: CGRect?, room: CGRect? = nil, sliding: Bool = false) {
        guard let rect, popover.isShown else { return }
        if let hangs, hangs == (rect, area, room) { return }
        // With no stack beside it, AppKit may have flipped the popover, and that side is the one to keep.
        if room != nil, hangs?.room == nil { side = shownSide }
        let before = side.tip(of: popover.positioningRect)
        hangs = (rect, area, room)
        if sliding {
            let tip = PinPopoverPlace(side, teardrop: rect, area: area, size: popover.contentSize, room: room).tip
            slideFrom = CGVector(dx: before.x - tip.x, dy: before.y - tip.y)
            slide.set(1)
            slide.animate(to: 0, duration: Settings.shared.motionUI.relayoutDuration)
        } else {
            place(at: popover.contentSize)
        }
    }

    /// Hangs the popover, `size` large, where its pin, the room and the slide under way say.
    private func place(at size: CGSize) {
        guard let hangs, let host, popover.isShown else { return }
        let place = PinPopoverPlace(side, teardrop: hangs.teardrop, area: hangs.area, size: size, room: hangs.room)
        let rect = place.rect.offsetBy(dx: slideFrom.dx * slide.value, dy: slideFrom.dy * slide.value)
        if edge != place.edge {
            // AppKit takes another edge only by being shown again.
            edge = place.edge
            popover.show(relativeTo: rect, of: host, preferredEdge: edge)
        } else if rect != popover.positioningRect {
            popover.positioningRect = rect
        }
    }

    /// The popover's height changed. A taller one moves first and a shorter one after, so at no step does it
    /// lack the room on its side, where AppKit would flip it.
    private func grow(to size: CGSize) {
        let taller = size.height > popover.contentSize.height
        if taller { place(at: size) }
        popover.contentSize = size
        if !taller { place(at: size) }
    }

    /// The side the popover is on as AppKit placed it.
    private var shownSide: PinPopoverPlace.Side {
        guard let host, let hostWindow = host.window, let window = controller.view.window else { return side }
        let frame = host.convert(hostWindow.convertFromScreen(window.frame), from: nil), from = popover.positioningRect
        let sides: [(PinPopoverPlace.Side, CGFloat)] = [(.right, frame.minX - from.maxX), (.left, from.minX - frame.maxX),
                                                        (.under, frame.minY - from.maxY), (.over, from.minY - frame.maxY)]
        guard let shown = sides.max(by: { $0.1 < $1.1 })?.0, shown.edge != side.edge else { return side }
        return shown
    }

    func update(_ pin: Pin, composer: EditorCore.Composer, live: PinLiveComments) {
        let duration = Settings.shared.motionUI.pinPopoverDuration
        field.agent = live.agent
        if field.words != composer.draft { field.words = composer.draft }
        let stateChanged = shownState.map { $0.resolved != pin.resolved || $0.number != pin.number } ?? true
        if stateChanged { showState(of: pin, over: duration) }
        let rowsChanged = stateChanged || shown?.comments != pin.comments || shown?.editing != composer.editing || self.live != live
        if rowsChanged {
            shown = (pin.comments, composer.editing)
            self.live = live
            showComments(of: pin, editing: composer.editing, over: duration)
        }
        // The person acted on a popover the editor opened without the keys, perhaps while it was still
        // coming up, before `popoverDidShow`.
        let tookKeys = composer.takesKeys && !takesKeys
        if tookKeys {
            takesKeys = true
            field.window?.makeKey()
        }
        // The field takes the keys unless a view still shown holds them: a row, or a button on it,
        // pressed from the keyboard may have gone with the rows.
        if rowsChanged || tookKeys, let window = field.window, window.isKeyWindow, field.currentEditor() == nil {
            let focus = window.firstResponder as? NSView
            let focusIsShown = focus.map { view in (rows + [self.composer]).contains { view.isDescendant(of: $0) } } ?? false
            if !focusIsShown { window.makeFirstResponder(field) }
        }
        showPlaceholder(resolved: pin.isResolved, over: duration)
        showPostable(over: duration)
        fit(over: duration)
    }

    /// The post button works only when the field holds words: an empty Return is how a comment is deleted or the popover closed.
    /// The ✓ posts them before it resolves while it does.
    func showPostable(over duration: Double) {
        post.isEnabled = replying
        post.contentTintColor = post.isEnabled ? .controlAccentColor : .tertiaryLabelColor
        firstRow?.show(resolve: resolveAction, over: duration)
    }

    private var replying: Bool { !field.words.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    /// What the ✓ does, which a new pin goes without.
    var resolveAction: ResolveAction? {
        guard let shownState, shownState.number > 0 else { return nil }
        return shownState.resolved == nil ? .resolve(replying: replying) : .reopen
    }

    /// Whether the pin is resolved, and by whom: the line over its comments.
    private func showState(of pin: Pin, over duration: Double) {
        shownState = (pin.resolved, pin.number)
        resolveControls.show(pin, now: opened, over: duration)
    }

    @objc private func postPressed() { sendWords(.post) }

    func resolvePressed() { sendWords(shownState?.resolved == nil ? .resolve : .reopen) }

    func close() {
        closing = true
        slide.stop()
        popover.close()
    }

    /// The rows and the composer, the field at its words' height, moving to their places over `duration`.
    /// The composer is laid out first: while the field is edited, its words wrap at the field's laid-out
    /// width, which lags the width `showComposerIndent` gave it until the next layout pass.
    func fit(over duration: Double) {
        composer.layoutSubtreeIfNeeded()
        field.editor.tallest = tallestField
        fieldHeight?.constant = wrappedHeight
        let ui = Settings.shared.motionUI
        column.show(rows, foot: composer, over: duration, growth: .init(duration: ui.pinFieldGrowDuration, power: ui.pinFieldGrowEase))
    }

    func popoverDidClose(_ notification: Notification) {
        if !closing { send(.close) }
    }
}
