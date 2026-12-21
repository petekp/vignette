import AppKit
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
    private var hosting: NSHostingView<DecisionRailView>?
    private var hideGeneration = 0

    var onStage: ((String) -> Void)?
    var onSend: (() -> Void)?
    var onDismiss: (() -> Void)?
    var onReturn: (() -> Void)?
    var onMessageEnd: (() -> Void)?
    var onClose: (() -> Void)?

    /// The rail is never shorter than this; a picture shorter still has the rail reach below it.
    static let minimumHeight: CGFloat = 380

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
            return
        }
        let model = DecisionRailModel(rail: DecisionRail(card: card, sent: sent))
        model.shown = self.model?.shown ?? false
        self.model = model
        let view = DecisionRailView(model: model, bar: bar,
                                    onStage: { [weak self] in self?.onStage?($0) },
                                    onSend: { [weak self] in self?.onSend?() },
                                    onDismiss: { [weak self] in self?.onDismiss?() },
                                    onReturn: { [weak self] in self?.onReturn?() },
                                    onMessageEnd: { [weak self] in self?.onMessageEnd?() },
                                    onClose: { [weak self] in self?.onClose?() })
        if let hosting {
            hosting.rootView = view
        } else {
            let hosting = NSHostingView(rootView: view)
            hosting.sizingOptions = []
            hosting.autoresizingMask = [.width, .height]
            let content = NSView()
            content.addSubview(hosting)
            panel.contentView = content
            self.hosting = hosting
        }
    }

    /// Puts the rail beside `frame`, its top at the picture's top and its foot at the bar's, inside
    /// `room`, the screen's visible frame. At once: the frame it follows is already on a spring.
    func place(beside frame: NSRect, barBottom: CGFloat, in room: NSRect) {
        guard model != nil else { return }
        let ui = Settings.shared.data.ui
        let margin = ui.annotationToolbarGap, pad = DecisionRailView.padding
        let x = min(frame.maxX + margin, room.maxX - margin - DecisionRailView.width)
        let top = min(frame.maxY, room.maxY - margin)
        let bottom = max(room.minY + margin, min(barBottom, top - Self.minimumHeight))
        let rail = NSRect(x: x, y: bottom, width: DecisionRailView.width, height: max(1, top - bottom))
        let framed = rail.insetBy(dx: -pad, dy: -pad)
        if panel.frame != framed { panel.setFrame(framed, display: true) }
        hosting?.frame = panel.contentView?.bounds ?? .zero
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
