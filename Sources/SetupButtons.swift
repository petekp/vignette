import AppKit
import SwiftUI

/// Back, the page dots and Continue, along the bottom of setup's window. SwiftUI takes longer than a
/// frame to build a button, so each one setup may need is built before the window shows, and a page
/// change fades between them.
@MainActor
final class SetupButtons: NSView {
    /// The buttons at the trailing end.
    enum Answer: Hashable {
        /// Continue or Done, with the window's default button when `isDefault`.
        case next(title: String, isDefault: Bool)
        /// Not Now and Use Live Ink.
        case liveInk
    }

    struct Shows: Equatable {
        let hasBack: Bool
        let answer: Answer
        let step: Int, steps: Int
    }

    static let height: CGFloat = buttonHeight + underneath
    private static let buttonHeight: CGFloat = 28
    private static let underneath: CGFloat = 20
    private static let side: CGFloat = 20

    private let model: SetupModel
    private var shows: Shows?
    private let back: SetupHost
    private var answers: [Answer: SetupHost] = [:]
    private let dots = SetupDots()

    init(model: SetupModel) {
        self.model = model
        back = SetupHost(rootView: AnyView(Button("Back") { model.go(by: -1) }.frame(height: Self.buttonHeight)))
        super.init(frame: NSRect(x: 0, y: 0, width: SetupView.width, height: Self.height))
        wantsLayer = true
        // Centred over the buttons rather than between them, so the dots stay on the window's centre
        // line whether or not there is a Back button, and however wide the buttons are.
        dots.frame = NSRect(x: 0, y: Self.underneath, width: bounds.width, height: Self.buttonHeight)
        addSubview(dots)
        back.placeHidden(in: self, y: Self.underneath, height: Self.buttonHeight) { _ in Self.side }
        for title in ["Continue", "Done"] {
            for isDefault in [true, false] { host(for: .next(title: title, isDefault: isDefault)) }
        }
        host(for: .liveInk)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func show(_ next: Shows, duration: Double) {
        guard next != shows else { return }
        let before = shows
        shows = next
        back.fade(up: next.hasBack, duration: duration)
        let coming = host(for: next.answer)
        if let before, before.answer != next.answer {
            let going = host(for: before.answer)
            let hadFocus = (window?.firstResponder as? NSView)?.isDescendant(of: going) ?? false
            going.fade(up: false, duration: duration)
            coming.fade(up: true, duration: duration)
            if hadFocus { window?.makeFirstResponder(coming) }
        } else {
            coming.fade(up: true, duration: duration)
        }
        dots.show(next.step, of: next.steps, duration: duration)
    }

    @discardableResult
    private func host(for answer: Answer) -> SetupHost {
        if let host = answers[answer] { return host }
        // The host's width is rounded up, so the buttons keep to its trailing end.
        let host = SetupHost(rootView: AnyView(
            buttons(for: answer).frame(height: Self.buttonHeight).frame(maxWidth: .infinity, alignment: .trailing)))
        answers[answer] = host
        host.placeHidden(in: self, y: Self.underneath, height: Self.buttonHeight) { SetupView.width - Self.side - $0 }
        return host
    }

    @ViewBuilder private func buttons(for answer: Answer) -> some View {
        switch answer {
        case .next(let title, let isDefault):
            Button(title) { [model] in model.next() }.keyboardShortcut(isDefault ? .defaultAction : nil)
        case .liveInk:
            HStack {
                Button("Not Now") { [model] in model.useLiveInk(false) }
                Button("Use Live Ink") { [model] in model.useLiveInk(true) }.keyboardShortcut(.defaultAction)
            }
        }
    }
}

extension SetupHost {
    /// Adds the part to `view`, as wide as it asks to be and out until `fade` brings it up.
    func placeHidden(in view: NSView, y: CGFloat, height: CGFloat, x: (_ width: CGFloat) -> CGFloat) {
        let width = fittingSize.width
        sizingOptions = []
        frame = NSRect(x: x(width), y: y, width: width, height: height)
        isHidden = true
        alphaValue = 0
        view.addSubview(self)
    }

    /// Fades the part in or out on setup's spring, from what is drawn now. One that is out is hidden,
    /// which keeps the Tab key off it.
    func fade(up: Bool, duration: Double) {
        guard isUp != up else { return }
        isUp = up
        if up { isHidden = false }
        layer?.fade(to: up ? 1 : 0, duration: duration)
        alphaValue = up ? 1 : 0
        guard !up else { return }
        guard duration > 0 else { return isHidden = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + SetupView.settles(duration)) { [weak self] in
            guard let self, !self.isUp else { return }
            self.isHidden = true
        }
    }
}

private extension CALayer {
    func fade(to opacity: Float, duration: Double) {
        let from = presentation()?.opacity ?? self.opacity
        self.opacity = opacity
        guard duration > 0, from != opacity else { return removeAnimation(forKey: "fade") }
        let spring = CASpringAnimation(perceptualDuration: duration, bounce: 0)
        spring.keyPath = "opacity"
        spring.fromValue = from
        spring.toValue = opacity
        spring.duration = spring.settlingDuration
        add(spring, forKey: "fade")
    }
}

/// A dot for each of setup's steps, the one it is on darker.
private final class SetupDots: NSView {
    private static let diameter: CGFloat = 7, gap: CGFloat = 7
    private var dots: [CALayer] = []

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func show(_ step: Int, of steps: Int, duration: Double) {
        isHidden = steps < 2
        setAccessibilityLabel("Page \(step + 1) of \(steps)")
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let isNew = dots.count != steps
        if isNew { make(steps) }
        for (index, dot) in dots.enumerated() { dot.fade(to: index == step ? 0.7 : 0.2, duration: isNew ? 0 : duration) }
        CATransaction.commit()
    }

    private func make(_ steps: Int) {
        dots.forEach { $0.removeFromSuperlayer() }
        let width = CGFloat(steps) * Self.diameter + CGFloat(steps - 1) * Self.gap
        dots = (0..<steps).map { index in
            let dot = CALayer()
            dot.frame = CGRect(x: (bounds.width - width) / 2 + CGFloat(index) * (Self.diameter + Self.gap),
                               y: (bounds.height - Self.diameter) / 2, width: Self.diameter, height: Self.diameter)
            dot.cornerRadius = Self.diameter / 2
            layer?.addSublayer(dot)
            return dot
        }
        colour()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        colour()
    }

    private func colour() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            for dot in dots { dot.backgroundColor = NSColor.labelColor.cgColor }
        }
    }
}
