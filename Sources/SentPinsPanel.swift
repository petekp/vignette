import AppKit
import QuartzCore

/// A clear panel over one screen that draws a sent comment's pins on their way, over every window and the corner, and passes
/// each press through.
@MainActor
final class SentPinsPanel: NSPanel {
    private let content = FlippedView(frame: .zero)
    private let pins: SentPinsLayer
    /// The screen it covers, in global top-left points.
    private let area: CGRect

    init(screen: NSScreen) {
        area = StateReport.flipped(screen.frame)
        pins = SentPinsLayer(scale: screen.backingScaleFactor, host: content)
        super.init(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
        ignoresMouseEvents = true
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        animationBehavior = .none
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        content.wantsLayer = true
        contentView = content
        content.layer?.addSublayer(pins.root)
        setFrame(screen.frame, display: false)
        pins.root.position = CGPoint(x: -area.minX, y: -area.minY)
        pins.root.opacity = strength
        passOverInWindowScreenshots()
        orderFrontRegardless()
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }

    /// Too faint to change a pixel, and yet drawn, so the pins can be shown in one frame.
    static let allButClear: Float = 0.001

    var strength = SentPinsPanel.allButClear {
        didSet {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            pins.root.opacity = strength
            CATransaction.commit()
        }
    }

    /// Places `look`, in global top-left points, with `light` in the pin on the card, and answers the gels left to draw.
    func place(_ look: SentPinsLook, light: CommentPinLook.Light, own: [Int], markStyle: MarkStyle) -> [PinGel] {
        if own.count > 1 { pins.makeRoom() }
        pins.hold(light)
        move(by: .zero)
        return pins.place(look.meeting(area), own: own, markStyle: markStyle, moving: true)
    }

    /// Moves all it draws from where it was placed.
    func move(by: CGVector) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        pins.root.position = CGPoint(x: by.dx - area.minX, y: by.dy - area.minY)
        CATransaction.commit()
    }

    func makeSpare() -> Bool { pins.makeSpare() }
}
