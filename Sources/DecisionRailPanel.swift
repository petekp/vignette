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
    /// Where `place` last put the rail, so a change in its height places it again.
    private var placed: (frame: NSRect, room: NSRect)?
    private var heightWatch: AnyCancellable?
    private var railFrame: NSRect?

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
                                    onChooseSession: { [weak self] in self?.onChooseSession?() })
        heightWatch = model.$naturalHeight.removeDuplicates().dropFirst().sink { [weak self] _ in
            DispatchQueue.main.async { self?.placeAgain() }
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
    /// it. At once: the frame it follows is already on a spring.
    func place(beside frame: NSRect, in room: NSRect) {
        guard let model else { return }
        placed = (frame, room)
        let rail = Self.railFrame(beside: frame, height: model.naturalHeight > 0 ? model.naturalHeight : Self.unmeasuredHeight,
                                  in: room, margin: Settings.shared.data.ui.annotationToolbarGap)
        railFrame = rail
        let framed = rail.insetBy(dx: -DecisionRailView.padding, dy: -DecisionRailView.padding)
        if panel.frame != framed { panel.setFrame(framed, display: true) }
        hosting?.frame = panel.contentView?.bounds ?? .zero
    }

    /// The rail's frame beside the picture `frame` for a rail of `height`, in screen points, y up.
    static func railFrame(beside frame: NSRect, height: CGFloat, in room: NSRect, margin: CGFloat) -> NSRect {
        let x = min(frame.maxX + margin, room.maxX - margin - DecisionRailView.width)
        let roomTop = room.maxY - margin, roomFoot = room.minY + margin
        let tall = min(height, roomTop - roomFoot)
        let top = min(max(min(frame.maxY, roomTop), roomFoot + tall), roomTop)
        return NSRect(x: x, y: top - tall, width: DecisionRailView.width, height: max(1, tall))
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
