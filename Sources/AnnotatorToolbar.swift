import AppKit
import Combine
import SwiftUI

/// The annotator's toolbar: a native panel that floats just below the image window, so it is
/// never clipped by the image and looks like the rest of macOS. The tools are the editor's; the
/// active one is the editor's to report, and a tap sets it there.
@MainActor
final class AnnotatorToolbar {
    let panel: ToolbarPanel
    /// The decision rail's panel beside the picture, which holds the message field while the open
    /// card asks a question (`Model.decides`). Its contents are the rail's.
    let railPanel: ToolbarPanel
    /// The panel the message field is in now.
    var fieldPanel: ToolbarPanel { model.decides ? railPanel : panel }
    let model = Model()
    var onTool: ((EditorCore.Tool) -> Void)?
    var onDone: (() -> Void)?
    var onSend: ((AgentDestination) -> Void)?
    /// A session picked in the target's menu, before the bar applies it.
    var onPick: ((AgentDestination) -> Void)?
    /// Esc in the message field: the keys go back to the editor.
    var onMessageEnd: (() -> Void)?
    /// A press on the bar, or the field losing the keys: typing in the message field next is a new
    /// undo step.
    var onMessageTypingEnded: (() -> Void)?
    /// Whether the picture has the keys.
    var editorHasKeys: (() -> Bool)?
    /// A press anywhere on the bar, its message field included.
    var onPress: (() -> Void)?
    /// Esc in a message field that took the keys on its own and is still empty: the editor closes.
    var onClose: (() -> Void)?
    /// Left or Right in that same field: the screenshot beside this one, as on the image.
    var onPage: ((EditorCore.Page, _ isRepeat: Bool) -> Void)?
    /// A key in that same field on a card that asks, which stages an option as on the image. True
    /// when it was taken.
    var onDecisionKey: ((EditorCore.Key) -> Bool)?
    /// Return or Cmd+Return in the rail's message field.
    var onDecisionReturn: (() -> Void)?
    /// Tab past the last control, or Shift+Tab past the first: the editor takes the focus back. False
    /// when it has no marks to take it, and the bar goes round its own controls.
    var onLeave: ((_ backward: Bool) -> Bool)?
    /// The target's frame in the hosting view, where its menu drops down from.
    private(set) var targetFrame: CGRect? {
        didSet {
            placeList()
            if targetFrame != oldValue { onDrawnFrames?() }
        }
    }
    /// The message field's height as its text needs it.
    private(set) var fieldHeight: CGFloat = 0 { didSet { placeList() } }
    /// Where the bar and its message box are drawn, in the hosting view (`drawnFrames`).
    private(set) var drawn: [DrawnPart: CGRect] = [:] { didSet { if drawn != oldValue { onDrawnFrames?() } } }
    /// `drawnFrames` changed, other than as the bar follows the picture's frame (`follow`).
    var onDrawnFrames: (() -> Void)?
    /// The pins are asked for, with the Comment tool's rect in `barView`: the editor lists every pin under it.
    var onPins: ((CGRect, NSView) -> Void)?
    /// The Comment tool's frame in the hosting view.
    private(set) var commentFrame: CGRect?
    /// Lists the pins once a press on the Comment tool has been held for `pinListHold`.
    var pinHold: DispatchWorkItem?
    let targetMenuActions = TargetMenuActions()
    private var hosting: NSHostingView<ToolbarView>!
    /// The view the bar is drawn in, where the target's frame is measured and its menu drops from.
    var barView: NSView { hosting }
    /// How far past the target its presses reach, as for every control on the bar.
    static var targetSlop: EdgeInsets { ToolbarView.slop }
    /// The panel's size for the bar as SwiftUI lays it out now, with `padding` on every side.
    var fittingSize: NSSize { hosting.fittingSize }
    private var keyObservers: [NSObjectProtocol] = []
    /// The key `model.toolLetter` holds, replayed into the field when a character follows it.
    var heldLetter: NSEvent?
    /// The `@` in the message whose sessions are listed, while they are.
    var atSearch: AtSearch?
    let sessionList = SessionList()
    /// The message's own changes, while an `@`'s words are read from it.
    var searchObservers: [NSObjectProtocol] = []
    var typingAsTyped: TypingAsTyped?
    private var messageReader: AnyCancellable?
    /// The `@`s of this message whose list closed, which an edit to their words may open again.
    var closedSearches: [AtSearch] = []
    /// The `@` after which the message names a session, while its pick waits (`pickNamedSession`).
    var namePending: AtSearch?
    /// The Return, Tab or Esc that closed the sessions' list, until another key comes.
    var keyThatClosedList: EditorCore.Key?
    /// An `@` typed on the image that waits for the message field (`keyOnImage`).
    var keysForMessage: KeysForMessage?
    /// Where `place` last put the bar, so a bar whose contents change width can centre again.
    var placedBelow: (frame: NSRect, gap: CGFloat)?
    /// Where a zoom or re-fit put the middle of the bar's top edge (`follow`), nil at its place.
    var carried: NSPoint?

    static let height: CGFloat = 44
    /// Room around the bar inside its panel for the shadow and the entrance motion.
    static let padding: CGFloat = 28
    /// The room above and below the bar that the message field grows into while it is typed in. The
    /// panel always has it, and it is clear, so it passes presses through: a panel that grew with the
    /// field would draw a frame at the new height before `position` moved it.
    static let messageRoom: CGFloat = 110

    /// The panel's frame without the message field's room: the bar, its padding, and its shadow.
    var barFrame: NSRect {
        panel.frame.insetBy(dx: 0, dy: Self.messageRoom)
    }
    var hideGeneration = 0

    /// A clear panel for the bar or the rail, which draw their own shadows: a window shadow cannot
    /// follow the animated content. Above the flight layer (`.statusBar`), so a flight into or out of
    /// the editor passes under it as the editor does, and its shadow never falls across the controls.
    static func makePanel() -> ToolbarPanel {
        let panel = ToolbarPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel, .fullSizeContentView], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.animationBehavior = .none
        panel.isMovable = false
        return panel
    }

    init() {
        let panel = Self.makePanel()
        self.panel = panel
        railPanel = Self.makePanel()
        hosting = NSHostingView(rootView: ToolbarView(model: model, onTool: { [weak self] in self?.clicked($0) },
                                                      onDone: { [weak self] in self?.onDone?() },
                                                      onSend: { [weak self] in self?.sendFromMessage() },
                                                      onReturn: { [weak self] in self?.returnInMessage() },
                                                      onTargetMenu: { [weak self] in self?.showTargetMenu() },
                                                      onFocusMessage: { [weak self] in self?.focusMessage() },
                                                      onTargetFrame: { [weak self] in self?.targetFrame = $0 },
                                                      onFieldHeight: { [weak self] in self?.fieldHeight = $0 },
                                                      onPins: { [weak self] in self?.showPins() },
                                                      onCommentFrame: { [weak self] in self?.commentFrame = $0 },
                                                      onWidth: { [weak self] in self?.refit() },
                                                      onDrawn: { [weak self] part, frame in self?.drawn[part] = frame },
                                                      onMessageEnd: { [weak self] in self?.onMessageEnd?() },
                                                      onClose: { [weak self] in self?.onClose?() }))
        // `position` alone sizes the panel, about the bar's centre (`onWidth`). As the window's
        // content view, the hosting view would resize the window from its left edge.
        hosting.sizingOptions = [.intrinsicContentSize]
        hosting.autoresizingMask = [.width, .height]
        let content = NSView()
        content.addSubview(hosting)
        panel.contentView = content
        takeTargetMenuPicks()
        panel.onTab = { [weak self] backward in self?.move(backward: backward) }
        panel.onKey = { [weak self] event in self?.keyDown(event) ?? false }
        panel.onPressMenu = { [weak self] event in
            guard let self else { return false }
            holdForPins(event)
            return pressTarget(event)
        }
        panel.onMenuKey = { [weak self] in
            guard let self, model.offer.offersTarget, targetFrame != nil else { return false }
            openTargetMenuFromKeys()
            return true
        }
        panel.onAt = { [weak self] place in self?.searchSessions(fromAt: place) }
        panel.onSearchKey = { [weak self] event in
            guard let self else { return false }
            return keysForMessage != nil ? holdForMessage(event) : searchKeyDown(event)
        }
        sessionList.onClick = { [weak self] row in self?.pickClicked(row) }
        model.onSessionsChanged = { [weak self] in self?.sessionsChanged() }
        // Undo sets the words without the text view's own notice.
        messageReader = model.$message.dropFirst().receive(on: DispatchQueue.main).sink { [weak self] _ in self?.readSearch() }
        panel.onPress = { [weak self] onField in
            guard let self else { return }
            onPress?()
            let hasAtAlone = atSearch?.isAlone == true
            if hasAtAlone, !onField { leaveSearch() }
            // The press may take the caret off an `@` alone, whose leaving is part of the same typing.
            if !hasAtAlone || !onField { onMessageTypingEnded?() }
            model.pressed()
            keepHeldTool()
            keysForMessage = nil
            guard !onField, model.focus != .message else { return }
            model.focus = nil
        }
        panel.onCommandReturn = { [weak self] in self?.sendFromMessage() }
        railPanel.onTab = panel.onTab
        railPanel.onKey = panel.onKey
        railPanel.onPress = { [weak self] onField in
            guard let self else { return }
            onPress?()
            onMessageTypingEnded?()
            keepHeldTool()
            if !onField, model.focus != .message { model.focus = nil }
        }
        railPanel.onCommandReturn = { [weak self] in self?.onDecisionReturn?() }
        keyObservers = [panel, railPanel].flatMap(observeKeys)
    }

    /// Sends to the bar's session as it is now. SwiftUI keeps a text field's submit action from before
    /// it took the caret, so an action that carried the session would send to the one before a pick.
    func send() {
        guard !model.sending, let destination = model.offer.destination else { return }
        onSend?(destination)
    }

    /// A field keeps first responder in a panel that is not key, and AppKit makes it the panel's
    /// first responder when the panel comes up. So the field counts as typed in only while its
    /// panel is key, and losing the keys ends typing in it, as a click elsewhere does.
    private func observeKeys(of panel: ToolbarPanel) -> [NSObjectProtocol] {
        [
            NotificationCenter.default.addObserver(forName: NSWindow.didBecomeKeyNotification, object: panel, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.model.keyed = true
                    self?.model.focus = .message
                }
            },
            NotificationCenter.default.addObserver(forName: NSWindow.didResignKeyNotification, object: panel, queue: .main) { [weak self, weak panel] _ in
                MainActor.assumeIsolated {
                    self?.model.keyed = false
                    self?.fieldLostKeys()
                    self?.onMessageTypingEnded?()
                    self?.keepHeldTool()
                    self?.model.tookKeysOnOpen = false
                    panel?.caretOnFocus = nil
                    if self?.model.focus == .message { self?.model.focus = nil }
                    _ = panel?.makeFirstResponder(nil)
                }
            },
        ]
    }

    /// Makes room for the bar, about its centre, when its width changed: Send and the target arrive
    /// with the session list, a pick in the menu renames the target, and Reply can give way to
    /// Send. It waits a turn, since SwiftUI reports the change from inside its layout.
    /// The bar itself springs to its new width inside the panel (`ToolbarView`); a swap's slide
    /// already under way carries on. Unlike `place`, it leaves a `hideSoon` or a `hide` alone, and a
    /// bar on its way out stays where it is.
    private func refit() {
        DispatchQueue.main.async { [weak self] in
            guard let self, model.shown || !panel.isVisible else { return }
            position(slide: sliding)
        }
    }

    /// The bar's own move, one spring per direction (the panel's centre and its top edge), so a move
    /// retargeted part way through keeps its velocity into the new place instead of restarting.
    lazy var slideX = Tween(initial: 0) { [weak self] _ in self?.applySlide() }
    lazy var slideY = Tween(initial: 0) { [weak self] _ in self?.applySlide() }
    /// Whether the two springs are the ones placing the panel. False while they are being seeded,
    /// so the half-seeded pair never reaches the panel.
    var sliding = false

    /// Orders the panel in hidden and lets the bar rise into place a turn later, so the
    /// entrance animates.
    func show() {
        hideGeneration += 1
        panel.orderFront(nil)
        panel.makeFirstResponder(nil)
        DispatchQueue.main.async { [weak self] in
            self?.model.shown = true
            self?.onDrawnFrames?()
        }
    }

    /// Takes the bar down unless another image asks for it first. The exit waits one turn of the
    /// run loop: a swap's park answer and the next `prepare` land in the same turn, so a bar that
    /// is about to be given a new place never fades out in between. The reducer says nothing about
    /// this, and does not have to: the queue's handover sends its `annotate` from that same turn.
    func hideSoon() {
        hideGeneration += 1
        let gen = hideGeneration
        DispatchQueue.main.async { [weak self] in
            guard let self, self.hideGeneration == gen else { return }
            self.hide()
        }
    }

    /// Fades the bar out, then orders the panel out.
    func hide() {
        hideGeneration += 1
        let gen = hideGeneration
        model.shown = false
        onDrawnFrames?()
        keysForMessage = nil
        endSearch()
        sliding = false
        slideX.stop(); slideY.stop()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2 * Settings.shared.motionScale) { [weak self] in
            guard let self, self.hideGeneration == gen else { return }
            self.panel.orderOut(nil)
        }
    }
}

extension AnnotatorToolbar {
    /// How long a press rests on the Comment tool before it lists the pins: longer than a slow click.
    static let pinListHold: TimeInterval = 0.4

    /// A click on a tool's button. After a hold has listed the pins, the release picks nothing.
    func clicked(_ tool: EditorCore.Tool) {
        if model.pinListHeld {
            model.pinListHeld = false
            return
        }
        press(tool)
    }

    /// A press on a tool, or Space on it: the tool, or the pins when the Comment tool is already in use.
    func press(_ tool: EditorCore.Tool) {
        if model.listsPins(onPressOf: tool) { showPins() } else { onTool?(tool) }
    }

    /// The pins, listed under the Comment tool.
    func showPins() {
        guard model.pinCount > 0, let frame = commentFrame else { return }
        let rect = barView.isFlipped ? frame : CGRect(x: frame.minX, y: barView.bounds.height - frame.maxY, width: frame.width, height: frame.height)
        onPins?(rect, barView)
    }

    /// A press went down on the bar. On the Comment tool, while there are pins, it lists them once it
    /// has been held there for `pinListHold`.
    func holdForPins(_ event: NSEvent) {
        pinHold?.cancel()
        pinHold = nil
        guard model.pinCount > 0, onCommentTool(event.locationInWindow) else { return }
        let hold = DispatchWorkItem { [weak self] in
            guard let self, model.shown, model.pinCount > 0, NSEvent.pressedMouseButtons & 1 != 0,
                  onCommentTool(panel.mouseLocationOutsideOfEventStream) else { return }
            model.pinListHeld = true
            endToolPress()
            showPins()
        }
        pinHold = hold
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.pinListHold, execute: hold)
    }

    /// `point`, in the panel's coordinates, is where a press reaches the Comment tool.
    private func onCommentTool(_ point: NSPoint) -> Bool {
        guard let frame = commentFrame else { return false }
        let local = barView.convert(point, from: nil)
        let pressed = CGPoint(x: local.x, y: barView.isFlipped ? local.y : barView.bounds.height - local.y)
        let slop = ToolbarView.toolSlop
        return CGRect(x: frame.minX - slop.leading, y: frame.minY - slop.top,
                      width: frame.width + slop.leading + slop.trailing, height: frame.height + slop.top + slop.bottom).contains(pressed)
    }

    /// The pin list's menu takes the held press's release, which the tool's button then never sees.
    /// A release far outside the bar ends the button's press without a click.
    private func endToolPress() {
        guard let release = NSEvent.mouseEvent(with: .leftMouseUp, location: NSPoint(x: -10_000, y: -10_000), modifierFlags: [],
                                               timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel.windowNumber,
                                               context: nil, eventNumber: 0, clickCount: 1, pressure: 0) else { return }
        panel.sendEvent(release)
    }
}
