import AppKit
import SwiftUI

/// A debug window that shows every state of the comments at once, beside the tweak panel, and redraws
/// as the Comments tweaks change. It draws them with the editor's own views and layers (`EditorPins`,
/// `PinLayer`, `PinPopover`, `PinHoverCard`) on sample pins. The popovers take typing, posting,
/// Delete and Resolve on their samples. Opened from the tweak panel's Comments section.
@MainActor
final class CommentsLabController: NSObject, NSWindowDelegate {
    private var panel: NSPanel?
    private var stage: CommentsLabStage?

    func show(beside window: NSWindow?) {
        let p = panel ?? make()
        if !p.isVisible { place(p, beside: window) }
        p.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        stage?.start()
    }

    private func make() -> NSPanel {
        let stage = CommentsLabStage()
        let bar = CommentsLabBar(stage: stage)
        let content = NSStackView(views: [bar, NSHostingView(rootView: PinCommentsLabKnobs()), stage])
        content.orientation = .vertical
        content.spacing = 0
        content.edgeInsets = NSEdgeInsets()
        let p = NSPanel(contentRect: CGRect(origin: .zero, size: content.fittingSize),
                        styleMask: [.titled, .closable, .utilityWindow], backing: .buffered, defer: false)
        p.title = "Comments Lab"
        p.isFloatingPanel = true
        p.level = .floating
        p.hidesOnDeactivate = false
        p.isReleasedWhenClosed = false
        p.delegate = self
        p.contentView = content
        self.stage = stage
        panel = p
        return p
    }

    /// Beside `window` on the side with more room, level with it, and inside the screen.
    private func place(_ lab: NSWindow, beside window: NSWindow?) {
        guard let screen = window?.screen ?? NSScreen.main else { return }
        let room = screen.visibleFrame, size = lab.frame.size
        let beside = window?.frame ?? CGRect(x: room.minX, y: room.midY, width: 0, height: 0)
        let right = room.maxX - beside.maxX, left = beside.minX - room.minX
        var x = right >= left ? beside.maxX + 12 : beside.minX - 12 - size.width
        var y = beside.maxY - size.height
        x = min(max(x, room.minX), room.maxX - size.width)
        y = min(max(y, room.minY), room.maxY - size.height)
        lab.setFrameOrigin(CGPoint(x: x, y: y))
    }

    func windowWillClose(_ notification: Notification) {
        stage?.stop()
        DispatchQueue.main.async { FocusReturn.shared.restore(reason: "comments lab closed") }
    }
}

@MainActor
private final class CommentsLabBar: NSView {
    private let stage: CommentsLabStage
    private let look = NSSegmentedControl(labels: ["Light", "Dark"], trackingMode: .selectOne, target: nil, action: nil)

    init(stage: CommentsLabStage) {
        self.stage = stage
        super.init(frame: .zero)
        look.target = self
        look.action = #selector(appearanceChanged)
        look.selectedSegment = NSApp.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? 1 : 0
        look.toolTip = "The popovers' and the hover cards' appearance"
        let replay = NSButton(title: "Replay", target: self, action: #selector(replayPressed))
        replay.keyEquivalent = "\r"
        replay.toolTip = "Open every popover and grow every hover card again"
        let caption = NSTextField(labelWithString: "Every Comments tweak redraws these as it changes.")
        caption.font = .preferredFont(forTextStyle: .caption1)
        caption.textColor = .secondaryLabelColor
        let row = NSStackView(views: [look, caption, NSView(), replay])
        row.orientation = .horizontal
        row.spacing = 12
        row.edgeInsets = NSEdgeInsets(top: 8, left: 12, bottom: 8, right: 12)
        row.translatesAutoresizingMaskIntoConstraints = false
        addSubview(row)
        [row.leadingAnchor.constraint(equalTo: leadingAnchor), row.trailingAnchor.constraint(equalTo: trailingAnchor),
         row.topAnchor.constraint(equalTo: topAnchor), row.bottomAnchor.constraint(equalTo: bottomAnchor),
         widthAnchor.constraint(equalToConstant: CommentsLabStage.size.width)].forEach { $0.isActive = true }
        stage.dark = look.selectedSegment == 1
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    @objc private func appearanceChanged() { stage.dark = look.selectedSegment == 1 }
    @objc private func replayPressed() { stage.replay() }
}
