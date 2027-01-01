import AppKit
import Combine
import SwiftUI

/// The decision rail's panel beside the picture of a card that asks (ADR 0039): what it shows for
/// the open card, where it sits, and its entrance and exit. The message field in it is the
/// toolbar's, on the toolbar's second panel (`AnnotatorToolbar.railPanel`), so typing, Esc and the
/// Command keys there work as they do on the bar.
@MainActor
final class DecisionRailPanel {
    let panel: ToolbarPanel
    private let bar: AnnotatorToolbar.Model
    /// The open card's rail, nil while the open card asks nothing.
    private(set) var model: DecisionRailModel?
    private var view: DecisionRailView?
    /// Where the press that is down goes, until it ends.
    private var press = DecisionRailView.Press.stays
    private var hideGeneration = 0
    /// Where `place` last put the rail, so a change in its height updates `railFrame`.
    private var placed: (frame: NSRect, room: NSRect)?
    private var heightWatch: AnyCancellable?
    private var railFrame: NSRect?
    private var selectionWatch: AnyCancellable?
    /// The message's selection when its box last followed it.
    private var selection = NSRange()
    /// Where the pointer is on the screen.
    var pointer: () -> CGPoint = { NSEvent.mouseLocation }
    private var pointerWatch: [Any] = []
    /// The rail's frame before its height last changed, while the rail is still on its way from it.
    private var leaving: NSRect?

    /// The rail's frame on screen while it is shown, nil while it is hidden or the open card asks nothing.
    var shownFrame: NSRect? { model?.shown == true ? railFrame : nil }

    var onStage: ((String) -> Void)?
    var onChangeAnswer: (() -> Void)?
    var onKeepAnswer: (() -> Void)?
    var onShow: ((URL) -> Void)?
    var onPoint: ((String?) -> Void)?
    var onType: (() -> Void)?
    var onChooseSession: (() -> Void)?
    var onSend: (() -> Void)?
    var onReturn: (() -> Void)?
    var onMessageEnd: (() -> Void)?
    var onClose: (() -> Void)?

    /// The rail's height before its content has been measured once.
    static let unmeasuredHeight: CGFloat = 380

    init(panel: ToolbarPanel, bar: AnnotatorToolbar.Model) {
        self.panel = panel
        self.bar = bar
        selectionWatch = NotificationCenter.default.publisher(for: NSTextView.didChangeSelectionNotification)
            .filter { [weak panel] in ($0.object as? NSTextView)?.window === panel }
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.followCaret()
                // A drag over the words keeps its mouse-up from the monitors.
                self?.passMouseBesideRail()
            }
    }

    isolated deinit { stopWatchingPointer() }

    /// The width the rail takes from the editor's room beside the picture, its gap included.
    static func reservedWidth(_ ui: UITweaks) -> CGFloat { DecisionRailView.width + ui.annotationToolbarGap }

    /// The open card's decision, with the options its earlier sends picked, or nil to take the rail away.
    func open(_ card: DecisionCard?, sent: [DecisionRail.Sent]) {
        guard let card else {
            if model != nil { hide() }
            model = nil
            heightWatch = nil
            placed = nil
            return
        }
        let model = DecisionRailModel(rail: DecisionRail(card: card, sent: sent))
        model.shown = self.model?.shown ?? false
        self.model = model
        let actions = DecisionRailView.Actions(
            onStage: { [weak self] in self?.onStage?($0) }, onChangeAnswer: { [weak self] in self?.onChangeAnswer?() },
            onKeepAnswer: { [weak self] in self?.onKeepAnswer?() }, onShow: { [weak self] in self?.onShow?($0) },
            onPoint: { [weak self] in self?.onPoint?($0) }, onSend: { [weak self] in self?.onSend?() },
            onReturn: { [weak self] in self?.onReturn?() }, onMessageEnd: { [weak self] in self?.onMessageEnd?() },
            onClose: { [weak self] in self?.onClose?() }, onType: { [weak self] in self?.onType?() },
            onChooseSession: { [weak self] in self?.onChooseSession?() }, onFocusField: { [weak self] in self?.focusField() })
        heightWatch = model.$naturalHeight.removeDuplicates().scan((old: 0, new: 0)) { (old: $0.new, new: $1) }.dropFirst().sink { [weak self] height in
            DispatchQueue.main.async {
                self?.placeAgain(wasMeasured: height.old > 0)
                self?.followCaret()
            }
        }
        let content = panel.contentView as? PointerView ?? PointerView()
        content.onPointer = { [weak self] point in
            self?.passMouseBesideRail()
            self?.view?.point(at: point)
        }
        if panel.contentView !== content { panel.contentView = content }
        if let before = view {
            before.isHidden = true
            AfterCommit.inTurn { before.removeFromSuperview() }
        }
        let view = DecisionRailView(model: model, bar: bar, actions: actions)
        view.pointer = { [weak self] in self?.pointerInPanel }
        view.frame = content.bounds
        content.addSubview(view)
        self.view = view
    }

    /// Puts the rail beside `frame`, the picture, inside `room`, the screen's visible frame: its top
    /// at the picture's top and as tall as what it holds, past the picture's foot when it holds more.
    /// It rises when the screen's foot would cut it, and scrolls only when the screen is shorter than
    /// it. The panel is as tall as the room, so the rail grows inside it with no window resized at each
    /// step. At once: the frame it follows is already on a spring.
    func place(beside frame: NSRect, in room: NSRect) {
        guard let model else { return }
        placed = (frame, room)
        let margin = Settings.shared.data.ui.annotationToolbarGap
        let rail = Self.railFrame(beside: frame, height: model.naturalHeight > 0 ? model.naturalHeight : Self.unmeasuredHeight,
                                  in: room, margin: margin)
        railFrame = rail
        let tall = max(1, room.height - 2 * margin), pictureTop = room.maxY - margin - frame.maxY
        if model.room != tall { model.room = tall }
        if model.place.pictureTop != pictureTop { model.place.pictureTop = pictureTop }
        let column = NSRect(x: rail.minX, y: room.minY + margin, width: rail.width, height: tall)
        let framed = column.insetBy(dx: -DecisionRailView.padding, dy: -DecisionRailView.padding)
        if panel.frame != framed { panel.setFrame(framed, display: true) }
        passMouseBesideRail()
    }

    /// While the panel is up, a press or a scroll beside the rail goes to what is under it: the panel ignores
    /// the mouse while the pointer is there. macOS 15 can give a window what falls on its clear pixels.
    private func watchPointer() {
        guard pointerWatch.isEmpty else { return }
        let events: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseUp, .rightMouseUp, .otherMouseUp]
        let heard: () -> Void = { [weak self] in MainActor.assumeIsolated { self?.passMouseBesideRail() } }
        // While it ignores the mouse, only the windows under it hear the pointer.
        pointerWatch.append(GlobalEvents.shared.add(matching: events) { _ in heard() })
        let presses: NSEvent.EventTypeMask = [.leftMouseDown, .leftMouseDragged]
        if let local = NSEvent.addLocalMonitorForEvents(matching: events.union(presses), handler: { [weak self] event in
            heard()
            return MainActor.assumeIsolated { self == nil ? event : self?.onWhatIsDrawn(event) }
        }) { pointerWatch.append(local) }
        passMouseBesideRail()
    }

    private func stopWatchingPointer() {
        pointerWatch.forEach(GlobalEvents.shared.remove)
        pointerWatch = []
    }

    /// A press while the rail moves, put where the part drawn under it comes to rest: AppKit finds a view there.
    private func onWhatIsDrawn(_ event: NSEvent) -> NSEvent? {
        guard event.window === panel, [.leftMouseDown, .leftMouseDragged, .leftMouseUp].contains(event.type) else { return event }
        if event.type == .leftMouseDown {
            press = view?.press(at: event.locationInWindow) ?? .stays
            if case .onWords = press { focusField() }
        }
        defer { if event.type == .leftMouseUp { press = .stays } }
        let drift: CGSize
        switch press {
        case .stays: return event
        case .onWords: return nil
        case .moves(let far): drift = far
        }
        let place = NSPoint(x: event.locationInWindow.x + drift.width, y: event.locationInWindow.y + drift.height)
        return NSEvent.mouseEvent(with: event.type, location: place, modifierFlags: event.modifierFlags, timestamp: event.timestamp, windowNumber: event.windowNumber,
                                  context: nil, eventNumber: event.eventNumber, clickCount: event.clickCount, pressure: event.pressure)
    }

    private var pointerInPanel: NSPoint? {
        let point = pointer()
        return panel.frame.contains(point) ? panel.convertPoint(fromScreen: point) : nil
    }

    private func passMouseBesideRail() {
        // A drag goes on where it began.
        guard !pointerWatch.isEmpty, NSEvent.pressedMouseButtons == 0 else { return }
        let point = pointer()
        let isOnRail = [railFrame, leaving].contains { $0.map { DecisionRailView.shape.path(in: $0).contains(point) } ?? false }
        let isBesideRail = panel.frame.contains(point) && !isOnRail
        if panel.ignoresMouseEvents != isBesideRail { panel.ignoresMouseEvents = isBesideRail }
    }

    /// The message field takes the keys, as from a press on its words (`AnnotatorToolbar.focusMessage`).
    private func focusField() {
        if let text = panel.firstResponder as? NSTextView { text.putCaret(at: .max) } else if !bar.message.isEmpty { panel.caretOnFocus = .max }
        bar.focus = .message
        panel.takeKeys()
        bar.askForMessage()
    }

    /// The rail's frame beside the picture `frame` for a rail of `height`, in screen points, y up.
    static func railFrame(beside frame: NSRect, height: CGFloat, in room: NSRect, margin: CGFloat) -> NSRect {
        let x = min(frame.maxX + margin, room.maxX - margin - DecisionRailView.width)
        let roomTop = room.maxY - margin, most = room.height - 2 * margin
        let tall = min(height, most)
        let top = roomTop - DecisionRailFit.top(height: tall, pictureTop: roomTop - frame.maxY, room: most)
        return NSRect(x: x, y: top - tall, width: DecisionRailView.width, height: max(1, tall))
    }

    /// Scrolls a message longer than its box to the end of the selection that moved. AppKit scrolls the
    /// text only inside its field, and the field is as tall as all its words.
    private func followCaret() {
        guard let model, model.naturalHeight > model.room, let text = panel.firstResponder as? NSTextView else { return }
        let old = selection, new = text.selectedRange()
        selection = new
        let startMoved = new.location != old.location, endMoved = new.upperBound != old.upperBound
        guard new.length == 0 || startMoved != endMoved, let words = text.enclosingScrollView?.documentView,
              let line = text.line(at: startMoved ? new.location : new.upperBound) else { return }
        words.scrollToVisible(words.convert(line, from: text))
    }

    /// The rail moves from the height it had, except when that was only the guess before it was measured.
    private func placeAgain(wasMeasured: Bool) {
        guard let placed else { return }
        let before = wasMeasured ? railFrame : nil
        leaving = before
        place(beside: placed.frame, in: placed.room)
        DispatchQueue.main.asyncAfter(deadline: .now() + Settings.shared.motionUI.relayoutDuration) { [weak self] in
            guard let self, leaving == before else { return }
            leaving = nil
            passMouseBesideRail()
        }
    }

    /// Orders the panel in and lets the rail slide into place a turn later, so the entrance animates.
    func show() {
        guard let model else { return }
        hideGeneration += 1
        panel.orderFront(nil)
        watchPointer()
        DispatchQueue.main.async { model.shown = true }
    }

    /// Fades the rail out, then orders the panel out unless the rail is asked for again first.
    func hide() {
        hideGeneration += 1
        let generation = hideGeneration
        model?.shown = false
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2 * Settings.shared.motionScale) { [weak self] in
            guard let self, hideGeneration == generation else { return }
            stopWatchingPointer()
            panel.orderOut(nil)
        }
    }
}

/// Says when the pointer moves over it, whichever app is active.
private final class PointerView: NSView {
    /// Where it is in the window, or nil once it has left.
    var onPointer: ((NSPoint?) -> Void)?

    override init(frame: NSRect) {
        super.init(frame: frame)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func mouseEntered(with event: NSEvent) { onPointer?(event.locationInWindow) }
    override func mouseMoved(with event: NSEvent) { onPointer?(event.locationInWindow) }
    override func mouseExited(with event: NSEvent) { onPointer?(nil) }
}

private extension NSTextView {
    /// The line that holds the caret at `place`, in the text view's coordinates.
    func line(at place: Int) -> NSRect? {
        guard let layout = layoutManager, let container = textContainer else { return nil }
        layout.ensureLayout(for: container)
        let length = (string as NSString).length
        guard length > 0 else { return nil }
        let line = place >= length && layout.extraLineFragmentTextContainer != nil
            ? layout.extraLineFragmentRect
            : layout.lineFragmentRect(forGlyphAt: layout.glyphIndexForCharacter(at: min(place, length - 1)), effectiveRange: nil)
        return line.offsetBy(dx: textContainerOrigin.x, dy: textContainerOrigin.y)
    }
}

/// What the decision rail draws besides the rail's own rules (`DecisionRail`): what the person
/// drew, and the moment's feedback on Return.
@MainActor
final class DecisionRailModel: ObservableObject {
    @Published var rail: DecisionRail { didSet { draw() } }
    /// The question and what came of its answer as the list draws them.
    @Published private(set) var drawn: Drawn
    /// The list's words are fading before the next ones take their place, with Reduce Motion.
    @Published private(set) var isSwapping = false
    /// Drives the entrance and exit.
    @Published var shown = false
    /// Whether Send has a session to go to.
    @Published var hasSession = false
    /// The person's own marks and comments on the picture, which go with Send.
    @Published var marks = 0
    @Published var comments = 0
    /// Whether the picture holds something of the person's that the answer's session has not got. Only for an
    /// answered question.
    @Published var drawingIsNew = false
    @Published var progress: DecisionProgress? { didSet { draw() } }
    /// The time the answer's age is said at.
    @Published var now = Date()
    /// The person's part of the drawing as the card opened, and whether that was new already.
    var opened: (drawing: DecisionDrawing, isNew: Bool)?
    /// Counts the presses of Return with nothing to send: each one pulses the options.
    @Published private(set) var pulses = 0
    /// Words under the message box for a moment, such as Return on an option that can't be undone.
    @Published private(set) var hint: String?
    /// The rail's height with nothing scrolled.
    @Published var naturalHeight: CGFloat = 0
    /// The most the rail may be: the screen's height between its margins.
    @Published var room: CGFloat = .greatestFiniteMagnitude
    let place = DecisionRailPlace()
    private var hintGeneration = 0
    private var swap: Task<Void, Never>?

    init(rail: DecisionRail) {
        self.rail = rail
        drawn = Drawn(rail: rail)
    }

    struct Drawn: Equatable {
        var rail: DecisionRail
        var progress: DecisionProgress?

        /// Whether drawing `other` moves nothing.
        func isLaidOut(as other: Drawn) -> Bool {
            rail.isFolded == other.rail.isFolded && rail.answer == other.rail.answer && progress == other.progress
        }
    }

    static let swapFade = 0.1

    /// Draws what the list holds now. With Reduce Motion a list laid out differently takes the place of the one before it once
    /// that one's words have faded, so no frame shows both.
    private func draw() {
        let next = Drawn(rail: rail, progress: progress), settings = Settings.shared
        let isSeen = shown && naturalHeight > 0
        let fades = settings.motionScale == 0 && settings.fadeScale > 0 && isSeen && !drawn.isLaidOut(as: next)
        guard fades else {
            swap?.cancel()
            swap = nil
            if isSwapping { isSwapping = false }
            if drawn != next { drawn = next }
            return
        }
        guard swap == nil else { return }
        isSwapping = true
        swap = Task { [weak self] in
            try? await Task.sleep(for: .seconds(Self.swapFade * settings.fadeScale))
            guard !Task.isCancelled, let self else { return }
            swap = nil
            isSwapping = false
            drawn = Drawn(rail: rail, progress: progress)
        }
    }

    func pulse() { pulses += 1 }

    static let hintSeconds: TimeInterval = 2.5

    func show(hint words: String) {
        hint = words
        hintGeneration += 1
        let generation = hintGeneration
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.hintSeconds) { [weak self] in
            guard let self, hintGeneration == generation else { return }
            hint = nil
        }
    }
}

/// How far under the top of the rail's panel the picture's top is. Apart from the model, since it
/// changes at every zoom step and only the rail's place follows it.
@MainActor
final class DecisionRailPlace: ObservableObject {
    @Published var pictureTop: CGFloat = 0
}
