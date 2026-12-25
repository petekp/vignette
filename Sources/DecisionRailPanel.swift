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
    private var hosting: NSHostingView<Root>?
    private var hideGeneration = 0
    /// Where `place` last put the rail, so a change in its height updates `railFrame`.
    private var placed: (frame: NSRect, room: NSRect)?
    private var heightWatch: AnyCancellable?
    private var railFrame: NSRect?
    private var selectionWatch: AnyCancellable?
    /// The message's selection when its box last followed it.
    private var selection = NSRange()

    /// The rail's frame on screen while it is shown, nil while it is hidden or the open card asks nothing.
    var shownFrame: NSRect? { model?.shown == true ? railFrame : nil }

    var onStage: ((String) -> Void)?
    var onPoint: ((String?) -> Void)?
    var onType: (() -> Void)?
    var onChooseSession: (() -> Void)?
    var onSend: (() -> Void)?
    var onReturn: (() -> Void)?
    var onMessageEnd: (() -> Void)?
    var onClose: (() -> Void)?

    /// The rail of one opening. SwiftUI would keep the last opening's state in the next one's view: a height it
    /// had measured already is not reported again, so the new model never got one.
    private struct Root: View {
        let rail: DecisionRailView
        var body: some View { rail.id(ObjectIdentifier(rail.model)) }
    }

    /// The rail's height before its content has been measured once.
    static let unmeasuredHeight: CGFloat = 380

    init(panel: ToolbarPanel, bar: AnnotatorToolbar.Model) {
        self.panel = panel
        self.bar = bar
        selectionWatch = NotificationCenter.default.publisher(for: NSTextView.didChangeSelectionNotification)
            .filter { [weak panel] in ($0.object as? NSTextView)?.window === panel }
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.followCaret() }
    }

    /// The width the rail takes from the editor's room beside the picture, its gap included.
    static func reservedWidth(_ ui: UITweaks) -> CGFloat { DecisionRailView.width + ui.annotationToolbarGap }

    /// The open card's decision, with the options its earlier sends picked, or nil to take the rail away.
    func open(_ card: DecisionCard?, sent: [DecisionRail.Sent]) {
        guard let card else {
            if model != nil { hide() }
            model = nil
            heightWatch = nil
            placed = nil
            railFrame = nil
            return
        }
        let model = DecisionRailModel(rail: DecisionRail(card: card, sent: sent))
        model.shown = self.model?.shown ?? false
        self.model = model
        let rail = DecisionRailView(model: model, bar: bar,
                                    onStage: { [weak self] in self?.onStage?($0) },
                                    onPoint: { [weak self] in self?.onPoint?($0) },
                                    onSend: { [weak self] in self?.onSend?() },
                                    onReturn: { [weak self] in self?.onReturn?() },
                                    onMessageEnd: { [weak self] in self?.onMessageEnd?() },
                                    onClose: { [weak self] in self?.onClose?() },
                                    onType: { [weak self] in self?.onType?() },
                                    onChooseSession: { [weak self] in self?.onChooseSession?() },
                                    onFocusField: { [weak self] in self?.focusField() })
        heightWatch = model.$naturalHeight.removeDuplicates().dropFirst().sink { [weak self] _ in
            DispatchQueue.main.async {
                self?.placeAgain()
                self?.followCaret()
            }
        }
        if let hosting {
            hosting.rootView = Root(rail: rail)
        } else {
            let hosting = NSHostingView(rootView: Root(rail: rail))
            hosting.sizingOptions = []
            hosting.autoresizingMask = [.width, .height]
            let content = NSView()
            content.addSubview(hosting)
            panel.contentView = content
            self.hosting = hosting
        }
    }

    /// Puts the rail beside `frame`, the picture, inside `room`, the screen's visible frame: its top
    /// at the picture's top and as tall as what it holds, past the picture's foot when it holds more.
    /// It rises when the screen's foot would cut it, and scrolls only when the screen is shorter than
    /// it. The panel is as tall as the room, so the rail grows inside it with no window resized at each
    /// step, and its clear pixels pass presses to what is behind. At once: the frame it follows is
    /// already on a spring.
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
        hosting?.frame = panel.contentView?.bounds ?? .zero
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
        words.scrollToVisible(words.convert(line.insetBy(dx: 0, dy: -DecisionRailView.wordsTop), from: text))
    }

    private func placeAgain() {
        guard let placed else { return }
        place(beside: placed.frame, in: placed.room)
    }

    /// Orders the panel in and lets the rail slide into place a turn later, so the entrance animates.
    func show() {
        guard let model else { return }
        hideGeneration += 1
        panel.orderFront(nil)
        DispatchQueue.main.async { model.shown = true }
    }

    /// Fades the rail out, then orders the panel out unless the rail is asked for again first.
    func hide() {
        hideGeneration += 1
        let generation = hideGeneration
        model?.shown = false
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2 * Settings.shared.motionScale) { [weak self] in
            guard let self, hideGeneration == generation else { return }
            panel.orderOut(nil)
        }
    }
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
    @Published var rail: DecisionRail
    /// Drives the entrance and exit.
    @Published var shown = false
    /// Whether Send has a session to go to.
    @Published var hasSession = false
    /// The person's own marks and comments on the picture, which go with Send.
    @Published var marks = 0
    @Published var comments = 0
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

    init(rail: DecisionRail) { self.rail = rail }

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
