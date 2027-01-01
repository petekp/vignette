import AppKit
import SwiftUI

struct SendSpinner: View {
    var body: some View { ProgressView().controlSize(.small).tint(.white) }
}

/// Send as it is drawn. The window server plays the title's way to its rest, so no step of it waits for the app. The view
/// has the button's size at rest, and its trailing edge stays in place while the leading one moves.
final class SendButtonView: NSButton {
    private struct Part {
        let item: SendTitleMotion.Item
        let layer: CALayer
        var spinner: NSView?
    }

    var onPress: () -> Void = {}
    private var face: SendTitleMotion.Face
    private var look: DecisionSendButton.Look
    private var run: SendTitleRun
    private var parts: [Part] = []
    private let fill = RailFace(cornerRadius: 7)
    /// Starts at the button's leading edge, where the words fade out.
    private let words = RailBox()
    /// Fades the words out at the trailing edge.
    private let inside = RailBox()
    private let trailingEdge = SendButtonView.edge(isLeading: false)

    init(_ face: SendTitleMotion.Face, _ look: DecisionSendButton.Look) {
        self.face = face
        self.look = look
        run = SendTitleRun(SendTitleMotion(face))
        super.init(frame: .zero)
        frame.size = restSize
        wantsLayer = true
        title = ""
        isBordered = false
        clipsToBounds = false
        target = self
        action = #selector(pressed)
        addSubview(fill)
        addSubview(words)
        words.addSubview(inside)
        inside.layer?.mask = trailingEdge
        addParts()
        colour(duration: 0)
        settle()
        setAccessibilityLabel(spoken)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    var restSize: CGSize { CGSize(width: onPixel(run.rest.width), height: SendTitleMotion.height) }
    override var intrinsicContentSize: NSSize { restSize }
    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() {}

    private var spoken: String {
        if case .title(let words) = face { words } else { "Sending" }
    }

    // MARK: What it shows

    func show(_ next: SendTitleMotion.Face, _ nextLook: DecisionSendButton.Look, isEnabled: Bool, at now: CFTimeInterval = CACurrentMediaTime()) {
        self.isEnabled = isEnabled
        if nextLook != look {
            look = nextLook
            colour(duration: 0.25 * Settings.shared.fadeScale)
        }
        guard next != face else { return }
        face = next
        setAccessibilityLabel(spoken)
        let settings = Settings.shared
        var title = run.title(at: now)
        title.show(next)
        run = SendTitleRun(title, from: now, motion: settings.motionScale, fades: settings.fadeScale)
        invalidateIntrinsicContentSize()
        addParts()
        play()
    }

    private func play() {
        let run = run, rest = run.rest
        CATransaction.begin()
        CATransaction.setCompletionBlock { [weak self] in
            if self?.run.start == run.start { self?.removeParts() }
        }
        settle()
        var moves = [RailMove(fill.layer, .x) { -$0.width }, RailMove(fill.layer, .width) { $0.width },
                     RailMove(words.layer, .x) { -$0.width }, RailMove(trailingEdge, .x) { $0.width }] as [RailMove<SendTitleMotion>]
        for part in parts {
            moves += [RailMove(part.layer, .x) { $0.x(of: part.item) }, RailMove(part.layer, .opacity) { $0.opacity(of: part.item.id) }]
        }
        // With Reduce Motion the width changes in one frame, which a curve through the steps would pass.
        let mode: CAAnimationCalculationMode = Settings.shared.motionScale > 0 ? .cubic : .discrete
        for move in moves { move.play(run.steps, to: rest, from: run.start, step: SendTitleRun.step, mode: mode) }
        CATransaction.commit()
    }

    /// Puts everything where it comes to rest.
    private func settle() {
        let rest = run.rest, width = onPixel(rest.width), height = SendTitleMotion.height
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        fill.frame = NSRect(x: bounds.width - width, y: 0, width: width, height: height)
        words.frame = fill.frame
        inside.frame = words.bounds
        trailingEdge.position.x = width
        // A title that starts with neither "Send" nor "Change to" is the only one to cross the leading edge.
        let crosses = parts.contains { $0.item.role == .whole }
        if crosses != (words.layer?.mask != nil) { words.layer?.mask = crosses ? Self.edge(isLeading: true) : nil }
        for part in parts {
            let x = onPixel(rest.x(of: part.item))
            if let spinner = part.spinner { spinner.frame.origin.x = x } else { part.layer.position.x = x }
            part.layer.opacity = Float(rest.opacity(of: part.item.id))
        }
        CATransaction.commit()
    }

    override func layout() {
        super.layout()
        settle()
    }

    private func onPixel(_ length: CGFloat) -> CGFloat {
        let scale = window?.backingScaleFactor ?? 2
        return (length * scale).rounded() / scale
    }

    private func colour(duration: Double) {
        let surface: Color = switch look {
        case .quiet: .primary.opacity(isDark ? 0.13 : 0.1)
        case .ready: .accentColor
        case .warning: Color(nsColor: .systemRed)
        }
        fill.show(.init(fill: surface, edge: .clear, lineWidth: 0), duration: duration)
        for part in parts { draw(part, duration: duration) }
    }

    private var isDark: Bool { effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua }

    private var ink: NSColor { look != .quiet ? .white : isDark ? .white.withAlphaComponent(0.6) : .black.withAlphaComponent(0.5) }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        colour(duration: 0)
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        for part in parts { draw(part) }
    }

    // MARK: Its parts

    private func addParts() {
        let new = (run.steps + [run.rest]).flatMap(\.items)
        for item in new where !parts.contains(where: { $0.item.id == item.id }) {
            parts.append(item.role == .spinner ? spinner(item) : text(item))
        }
    }

    private func removeParts() {
        let rest = Set(run.rest.items.map(\.id))
        for part in parts where !rest.contains(part.item.id) {
            part.spinner?.removeFromSuperview()
            part.layer.removeFromSuperlayer()
        }
        parts.removeAll { !rest.contains($0.item.id) }
    }

    private func text(_ item: SendTitleMotion.Item) -> Part {
        let layer = CALayer(), height = ceil((item.text as NSString).size(withAttributes: [.font: SendTitleMotion.font]).height)
        layer.anchorPoint = .zero
        layer.frame = CGRect(x: 0, y: ((SendTitleMotion.height - height) / 2).rounded(), width: ceil(item.width) + 2, height: height)
        inside.layer?.addSublayer(layer)
        let part = Part(item: item, layer: layer)
        draw(part)
        return part
    }

    private func draw(_ part: Part, duration: Double = 0) {
        guard part.spinner == nil else { return }
        let scale = window?.backingScaleFactor ?? 2, size = part.layer.bounds.size
        guard let context = CGContext(data: nil, width: Int(size.width * scale), height: Int(size.height * scale), bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
        context.scaleBy(x: scale, y: scale)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        (part.item.text as NSString).draw(at: .zero, withAttributes: [.font: SendTitleMotion.font, .foregroundColor: ink])
        NSGraphicsContext.restoreGraphicsState()
        guard let glyphs = context.makeImage() else { return }
        part.layer.contentsScale = scale
        part.layer.fade("contents", to: glyphs, duration: duration)
    }

    private func spinner(_ item: SendTitleMotion.Item) -> Part {
        let view = NSHostingView(rootView: SendSpinner()), side = SendTitleMotion.spinnerWidth
        let box = RailBox()
        box.setAccessibilityHidden(true)
        box.frame = NSRect(x: 0, y: (SendTitleMotion.height - side) / 2, width: side, height: side)
        view.frame = box.bounds
        box.addSubview(view)
        inside.addSubview(box)
        return Part(item: item, layer: box.layer ?? CALayer(), spinner: box)
    }

    /// A mask that is clear up to `margin` from one edge of the button and full from `padding`.
    private static func edge(isLeading: Bool) -> CAGradientLayer {
        let edge = CAGradientLayer(), length = DecisionRailView.width
        edge.anchorPoint = CGPoint(x: isLeading ? 0 : 1, y: 0)
        edge.bounds = CGRect(x: 0, y: 0, width: length, height: SendTitleMotion.height)
        edge.startPoint = CGPoint(x: isLeading ? 0 : 1, y: 0.5)
        edge.endPoint = CGPoint(x: isLeading ? 1 : 0, y: 0.5)
        edge.colors = [CGColor.clear, CGColor.clear, CGColor.black, CGColor.black]
        edge.locations = [0, SendTitleMotion.margin / length, SendTitleMotion.padding / length, 1].map { NSNumber(value: Double($0)) }
        return edge
    }

    // MARK: The press

    /// Where the button is drawn, in its own points.
    private var drawnPlace: NSRect {
        let width = run.title(at: CACurrentMediaTime()).width
        return NSRect(x: bounds.width - width, y: 0, width: width, height: SendTitleMotion.height)
    }

    private var isHeld = false { didSet { layer?.opacity = isHeld ? 0.8 : 1 } }

    override func hitTest(_ point: NSPoint) -> NSView? { drawnPlace.contains(convert(point, from: superview)) ? self : nil }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { isHeld = isEnabled }
    override func mouseDragged(with event: NSEvent) { isHeld = isEnabled && holds(event) }

    override func mouseUp(with event: NSEvent) {
        let presses = isHeld && isEnabled && holds(event)
        isHeld = false
        if presses { onPress() }
    }

    private func holds(_ event: NSEvent) -> Bool { drawnPlace.contains(convert(event.locationInWindow, from: nil)) }

    @objc private func pressed() { onPress() }

    override var focusRingMaskBounds: NSRect { bounds }
    override func drawFocusRingMask() { NSBezierPath(roundedRect: bounds, xRadius: 7, yRadius: 7).fill() }
}
